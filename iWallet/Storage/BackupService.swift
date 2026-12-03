import CommonCrypto
import CryptoKit
import Foundation
import Security
import SwiftData

enum BackupError: LocalizedError {
    case weakPassword
    case invalidFile
    case unsupportedVersion
    case openingFailed
    case keyDerivationFailed
    case archiveTooLarge

    var errorDescription: String? {
        switch self {
        case .weakPassword: String(localized: "Use a backup password with at least twelve characters.")
        case .invalidFile: String(localized: "Choose a valid iWallet backup file.")
        case .unsupportedVersion: String(localized: "This backup requires a newer version of iWallet.")
        case .openingFailed: String(localized: "Check the backup password and try again. The file may also be damaged.")
        case .keyDerivationFailed: String(localized: "The backup encryption key could not be created.")
        case .archiveTooLarge: String(localized: "This backup exceeds the 128 MB limit.")
        }
    }
}

@MainActor
enum BackupService {
    private struct Archive: Codable {
        let cards: [CardRecord]
        let orders: [OrderRecord]
        let payments: [PaymentRecord]
        let expenses: [ExpenseSnapshot]?
    }

    private struct CardRecord: Codable {
        let id: UUID
        let createdAt: Date
        let sortOrder: Int
        let draft: CardDraft
        let secretRevision: UUID?
        let logoFile: String?
        let frontFile: String?
        let backFile: String?
        let backgroundFile: String?

        init(_ card: WalletCard, draft: CardDraft) {
            id = card.id
            createdAt = card.createdAt
            sortOrder = card.sortOrder
            self.draft = draft
            secretRevision = card.secretRevision
            logoFile = card.logoImage
            frontFile = card.frontImage
            backFile = card.backImage
            backgroundFile = card.backgroundImage
        }

        func matchingArtwork(for card: WalletCard) -> [(String, Data)] {
            guard card.type != .payment else { return [] }
            let candidates = [
                (logoFile, card.logoImage, draft.logoImage),
                (frontFile, card.frontImage, draft.frontImage),
                (backFile, card.backImage, draft.backImage),
                (backgroundFile, card.backgroundImage, draft.backgroundImage)
            ]
            return candidates.compactMap { archived, current, data in
                guard let archived, archived == current, let data else { return nil }
                return (archived, data)
            }
        }
    }

    private struct OrderRecord: Codable {
        let id: UUID
        let merchant: String
        let date: Date
        let amount: Decimal
        let currencyCode: String
        let status: OrderStatus
        let trackingNote: String

        init(_ order: WalletOrder) {
            id = order.id
            merchant = order.merchant
            date = order.date
            amount = order.amount
            currencyCode = order.currencyCode
            status = order.status
            trackingNote = order.trackingNote
        }

        func makeModel() -> WalletOrder {
            WalletOrder(id: id, merchant: merchant, date: date, amount: amount, currencyCode: currencyCode,
                        status: status, trackingNote: trackingNote)
        }
    }

    private struct PaymentRecord: Codable {
        let id: UUID
        let merchant: String
        let amount: Decimal
        let currencyCode: String
        let nextDate: Date
        let linkedCardID: UUID?
        let cadence: PaymentCadence

        init(_ payment: RecurringPayment) {
            id = payment.id
            merchant = payment.merchant
            amount = payment.amount
            currencyCode = payment.currencyCode
            nextDate = payment.nextDate
            linkedCardID = payment.linkedCardID
            cadence = payment.cadence
        }

        func makeModel(linkedCardIDs: Set<UUID>) -> RecurringPayment {
            RecurringPayment(
                id: id, merchant: merchant, amount: amount, currencyCode: currencyCode, nextDate: nextDate,
                linkedCardID: linkedCardID.flatMap { linkedCardIDs.contains($0) ? $0 : nil }, cadence: cadence
            )
        }
    }

    private static let magic = Data("IWALLET".utf8)
    private static let version: UInt8 = 1
    private static let saltSize = 16
    nonisolated static let maximumSize = 128 * 1_024 * 1_024
    nonisolated static let minimumPasswordLength = 12

    static func export(from context: ModelContext, password: String) throws -> Data {
        guard password.count >= minimumPasswordLength else { throw BackupError.weakPassword }
        let cards = try context.fetch(FetchDescriptor<WalletCard>(sortBy: [SortDescriptor(\.sortOrder)]))
        let archive = Archive(
            cards: try cards.map { try CardRecord($0, draft: WalletStore.completeDraft(for: $0)) },
            orders: try context.fetch(FetchDescriptor<WalletOrder>()).map(OrderRecord.init),
            payments: try context.fetch(FetchDescriptor<RecurringPayment>()).map(PaymentRecord.init),
            expenses: ExpenseLedger.uniqueSnapshots(from: try context.fetch(FetchDescriptor<ExpenseEntry>()))
        )
        let contents = try JSONEncoder().encode(archive)
        guard contents.count <= maximumSize - 64 else { throw BackupError.archiveTooLarge }

        let salt = try randomSalt()
        let header = magic + Data([version]) + salt
        let key = try deriveKey(password: password, salt: salt)
        let sealed = try AES.GCM.seal(contents, using: key, authenticating: header)
        guard let combined = sealed.combined else { throw BackupError.keyDerivationFailed }
        return header + combined
    }

    @discardableResult
    static func importBackup(_ data: Data, password: String, into context: ModelContext) throws -> Int {
        guard data.count <= maximumSize else { throw BackupError.archiveTooLarge }
        let headerSize = magic.count + 1 + saltSize
        guard data.count >= headerSize + 28, data.starts(with: magic) else { throw BackupError.invalidFile }
        let versionIndex = data.index(data.startIndex, offsetBy: magic.count)
        guard data[versionIndex] == version else { throw BackupError.unsupportedVersion }
        let header = Data(data.prefix(headerSize))
        let key = try deriveKey(password: password, salt: Data(header.suffix(saltSize)))
        let contents: Data
        do {
            let sealed = try AES.GCM.SealedBox(combined: data.dropFirst(headerSize))
            contents = try AES.GCM.open(sealed, using: key, authenticating: header)
        } catch {
            throw BackupError.openingFailed
        }
        guard let archive = try? JSONDecoder().decode(Archive.self, from: contents) else {
            throw BackupError.invalidFile
        }

        let existing = try context.fetch(FetchDescriptor<WalletCard>())
        let existingCards = Dictionary(existing.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var cardIDs = Set(existing.map(\.id))
        var inspectedIDs = Set<UUID>()
        var orderIDs = Set(try context.fetch(FetchDescriptor<WalletOrder>()).map(\.id))
        var paymentIDs = Set(try context.fetch(FetchDescriptor<RecurringPayment>()).map(\.id))
        let existingExpenses = try context.fetch(FetchDescriptor<ExpenseEntry>())
        var expenseIDs = Set(existingExpenses.map(\.id))
        var expenseReferences = Set(existingExpenses.compactMap(\.sourceReference))
        var position = (existing.map(\.sortOrder).max() ?? -1) + 1
        var pending: [WalletStore.PendingCard] = []
        var restoredFiles: [String] = []
        var secretRollbacks: [() -> Void] = []
        var imported = 0
        do {
            for record in archive.cards.sorted(by: { $0.sortOrder < $1.sortOrder }) where inspectedIDs.insert(record.id).inserted {
                if let card = existingCards[record.id] {
                    let initialFileCount = restoredFiles.count
                    for (name, image) in record.matchingArtwork(for: card) {
                        if try ImageStore.restore(image, named: name) {
                            restoredFiles.append(name)
                        }
                    }
                    let rollback = try WalletStore.prepareSecretRestore(
                        for: card, draft: record.draft, revision: record.secretRevision
                    )
                    if let rollback { secretRollbacks.append(rollback) }
                    if restoredFiles.count != initialFileCount || rollback != nil { imported += 1 }
                    continue
                }
                let change = try WalletStore.prepareInsertion(
                    record.draft, id: record.id, createdAt: record.createdAt, sortOrder: position,
                    secretRevision: record.secretRevision, in: context
                )
                pending.append(change)
                cardIDs.insert(record.id)
                position += 1
                imported += 1
            }
            for order in archive.orders where orderIDs.insert(order.id).inserted {
                context.insert(order.makeModel())
                imported += 1
            }
            for payment in archive.payments where paymentIDs.insert(payment.id).inserted {
                context.insert(payment.makeModel(linkedCardIDs: cardIDs))
                imported += 1
            }
            for expense in archive.expenses ?? [] where expenseIDs.insert(expense.id).inserted {
                let draft = try ExpenseStore.normalized(ExpenseDraft(snapshot: expense))
                if let reference = draft.sourceReference, !expenseReferences.insert(reference).inserted {
                    continue
                }
                context.insert(ExpenseEntry(id: expense.id, draft: draft))
                imported += 1
            }
            try context.save()
        } catch {
            context.rollback()
            pending.reversed().forEach { $0.rollback() }
            restoredFiles.forEach(ImageStore.remove)
            secretRollbacks.reversed().forEach { $0() }
            throw error
        }
        pending.forEach { $0.commit() }
        return imported
    }

    private static func randomSalt() throws -> Data {
        var salt = Data(repeating: 0, count: saltSize)
        let status = salt.withUnsafeMutableBytes { bytes in
            SecRandomCopyBytes(kSecRandomDefault, bytes.count, bytes.baseAddress!)
        }
        guard status == errSecSuccess else { throw BackupError.keyDerivationFailed }
        return salt
    }

    private static func deriveKey(password: String, salt: Data) throws -> SymmetricKey {
        let passwordBytes = password.utf8CString
        var bytes = Data(repeating: 0, count: 32)
        let status = bytes.withUnsafeMutableBytes { output in
            salt.withUnsafeBytes { salt in
                passwordBytes.withUnsafeBufferPointer { password in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2), password.baseAddress!, password.count - 1,
                        salt.bindMemory(to: UInt8.self).baseAddress!, salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 600_000,
                        output.bindMemory(to: UInt8.self).baseAddress!, output.count
                    )
                }
            }
        }
        guard status == kCCSuccess else { throw BackupError.keyDerivationFailed }
        return SymmetricKey(data: bytes)
    }
}
