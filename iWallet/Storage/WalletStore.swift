import Foundation
import SwiftData

enum WalletStoreError: LocalizedError {
    case unavailableSecrets
    case unavailableArtwork

    var errorDescription: String? {
        switch self {
        case .unavailableSecrets: String(localized: "This card’s secure details are unavailable on this device.")
        case .unavailableArtwork: String(localized: "Some card photos are unavailable on this device.")
        }
    }
}

@MainActor
enum WalletStore {
    static var synchronizeSecrets = false

    static func upsert(_ draft: CardDraft, editing card: WalletCard? = nil, in context: ModelContext) throws -> WalletCard {
        let existingOrder = try context.fetch(FetchDescriptor<WalletCard>()).map(\.sortOrder).max() ?? -1
        let change = try prepare(
            draft, editing: card, id: card?.id ?? UUID(), createdAt: card?.createdAt ?? .now,
            sortOrder: card?.sortOrder ?? existingOrder + 1, in: context
        )
        do {
            try context.save()
        } catch {
            context.rollback()
            change.rollback()
            throw error
        }
        change.commit()
        return change.card
    }

    static func delete(_ card: WalletCard, in context: ModelContext) throws {
        let artwork = [card.logoImage, card.frontImage, card.backImage, card.backgroundImage]
        let payments = try context.fetch(FetchDescriptor<RecurringPayment>()).filter { $0.linkedCardID == card.id }
        let snapshot = needsSecrets(card) ? try SecretSnapshot(key: secretKey(for: card)) : nil
        do {
            try snapshot?.remove()
            payments.forEach { $0.linkedCardID = nil }
            context.delete(card)
            try context.save()
        } catch {
            context.rollback()
            snapshot?.restore()
            throw error
        }
        artwork.forEach(ImageStore.remove)
    }

    static func duplicate(_ card: WalletCard, in context: ModelContext) throws -> WalletCard {
        var draft = try completeDraft(for: card)
        draft.title = String(localized: "\(card.title) Copy")
        draft.isFavorite = false
        return try upsert(draft, in: context)
    }

    static func reorder(_ cards: [WalletCard], in context: ModelContext) throws {
        for (position, card) in cards.enumerated() {
            card.sortOrder = position
        }
        try save(context)
    }

    static func setFavorite(_ isFavorite: Bool, for card: WalletCard, in context: ModelContext) throws {
        card.isFavorite = isFavorite
        try save(context)
    }

    static func secrets(for card: WalletCard) throws -> CardSecrets {
        guard needsSecrets(card) else { return CardSecrets() }
        let key = secretKey(for: card)
        let local = KeychainStore()
        let sync = KeychainStore(synchronizable: true)
        let data: Data?
        if let localData = try local.data(for: key) {
            data = localData
            if synchronizeSecrets, (try? sync.data(for: key)) == nil {
                try? sync.set(localData, for: key)
            }
        } else {
            data = synchronizeSecrets ? try sync.data(for: key) : nil
            if let data {
                try? local.set(data, for: key)
            }
        }
        let secrets = try data.map { try JSONDecoder().decode(CardSecrets.self, from: $0) } ?? CardSecrets()
        guard (!card.hasMemberNumber || !secrets.memberNumber.isEmpty),
              (card.barcodeFormat == nil || !secrets.barcodePayload.isEmpty) else {
            throw WalletStoreError.unavailableSecrets
        }
        return secrets
    }

    static func synchronizeExistingSecrets(in context: ModelContext) throws {
        guard synchronizeSecrets else { return }
        let local = KeychainStore()
        let sync = KeychainStore(synchronizable: true)
        for card in try context.fetch(FetchDescriptor<WalletCard>()) where needsSecrets(card) {
            let key = secretKey(for: card)
            if let localData = try local.data(for: key), try sync.data(for: key) == nil {
                try sync.set(localData, for: key)
            }
        }
    }

    static func completeDraft(for card: WalletCard) throws -> CardDraft {
        let draft = CardDraft(card: card, secrets: try secrets(for: card))
        guard (card.logoImage == nil || draft.logoImage != nil),
              (card.frontImage == nil || draft.frontImage != nil),
              (card.backImage == nil || draft.backImage != nil),
              (card.backgroundImage == nil || draft.backgroundImage != nil) else {
            throw WalletStoreError.unavailableArtwork
        }
        return draft
    }

    struct PendingCard {
        let card: WalletCard
        let rollback: () -> Void
        let commit: () -> Void
    }

    static func prepareInsertion(
        _ draft: CardDraft, id: UUID, createdAt: Date, sortOrder: Int,
        secretRevision: UUID? = nil, in context: ModelContext
    ) throws -> PendingCard {
        try prepare(
            draft, editing: nil, id: id, createdAt: createdAt, sortOrder: sortOrder,
            archivedRevision: secretRevision, in: context
        )
    }

    static func prepareSecretRestore(
        for card: WalletCard, draft: CardDraft, revision: UUID?
    ) throws -> (() -> Void)? {
        guard let revision, card.secretRevision == revision, needsSecrets(card),
              card.barcodeFormat == draft.barcodeFormat else { return nil }
        let secrets = CardSecrets(memberNumber: draft.memberNumber.trimmed, barcodePayload: draft.barcodePayload)
        guard card.hasMemberNumber == !secrets.memberNumber.isEmpty,
              (card.barcodeFormat != nil) == !secrets.barcodePayload.isEmpty else { return nil }
        let snapshot = try SecretSnapshot(key: secretKey(for: card))
        guard snapshot.local.data == nil else { return nil }
        do {
            try snapshot.write(secrets)
        } catch {
            snapshot.restore()
            throw error
        }
        return { snapshot.restore() }
    }

    private static func prepare(
        _ draft: CardDraft, editing: WalletCard?, id: UUID, createdAt: Date, sortOrder: Int,
        archivedRevision: UUID? = nil, in context: ModelContext
    ) throws -> PendingCard {
        try CardValidation.validate(draft)
        let secrets = CardSecrets(memberNumber: draft.memberNumber.trimmed, barcodePayload: draft.barcodePayload)
        let previousSecrets = try editing.map { try self.secrets(for: $0) }
        let previousKey = editing.flatMap { needsSecrets($0) ? secretKey(for: $0) : nil }
        let revision: UUID?
        if secrets.isEmpty {
            revision = nil
        } else if previousSecrets == secrets, let unchangedRevision = editing?.secretRevision {
            revision = unchangedRevision
        } else {
            revision = archivedRevision ?? UUID()
        }
        let newKey = revision.map { secretKey(id: id, revision: $0) }
        let snapshot = try newKey.map { try SecretSnapshot(key: $0) }
        let artwork: [(data: Data?, location: ReferenceWritableKeyPath<WalletCard, String?>)] = [
            (draft.logoImage, \.logoImage),
            (draft.frontImage, \.frontImage),
            (draft.backImage, \.backImage),
            (draft.backgroundImage, \.backgroundImage)
        ]
        var preparedArtwork: [(location: ReferenceWritableKeyPath<WalletCard, String?>, previous: String?, current: String?)] = []
        var newFiles: [String] = []
        do {
            for image in artwork {
                let previous = editing?[keyPath: image.location]
                let existingData = ImageStore.load(previous)
                let current: String?
                // Preserve a name received through CloudKit when its file lives on another device.
                if draft.type != .payment, image.data == existingData {
                    current = previous
                } else {
                    current = try ImageStore.save(image.data)
                    if let current { newFiles.append(current) }
                }
                preparedArtwork.append((image.location, previous, current))
            }
            try snapshot?.write(secrets)
        } catch {
            newFiles.forEach(ImageStore.remove)
            snapshot?.restore()
            throw error
        }

        let card = editing ?? WalletCard(id: id, createdAt: createdAt)
        card.type = draft.type
        card.title = draft.title.trimmed
        let categoryName = draft.categoryName?.trimmed
        card.categoryName = categoryName?.isEmpty == false ? categoryName : nil
        card.issuer = draft.issuer.trimmed
        card.programName = draft.programName.trimmed
        card.memberName = draft.memberName.trimmed
        card.status = draft.status.trimmed
        card.expiryDate = draft.expiryDate
        card.last4 = draft.last4.trimmed
        card.theme = draft.theme
        card.design = draft.design
        for image in preparedArtwork {
            card[keyPath: image.location] = image.current
        }
        card.notes = draft.notes.trimmed
        card.barcodeFormat = draft.barcodeFormat
        card.sortOrder = sortOrder
        card.isFavorite = draft.isFavorite
        card.hasMemberNumber = !secrets.memberNumber.isEmpty
        card.secretRevision = revision
        card.displayFields = draft.displayFields.filter { draft.type != .payment || $0 != .memberNumber }
        if editing == nil { context.insert(card) }

        let replacedFiles = preparedArtwork.compactMap { image in
            image.previous == image.current ? nil : image.previous
        }
        let createdFiles = newFiles
        return PendingCard(
            card: card,
            rollback: {
                createdFiles.forEach(ImageStore.remove)
                snapshot?.restore()
            },
            commit: {
                replacedFiles.forEach(ImageStore.remove)
                if let previousKey, previousKey != newKey {
                    try? SecretSnapshot(key: previousKey).remove()
                }
            }
        )
    }

    private static func needsSecrets(_ card: WalletCard) -> Bool {
        card.type != .payment && (card.hasMemberNumber || card.barcodeFormat != nil)
    }

    private static func secretKey(for card: WalletCard) -> String {
        guard let revision = card.secretRevision else { return card.id.uuidString }
        return secretKey(id: card.id, revision: revision)
    }

    private static func secretKey(id: UUID, revision: UUID) -> String {
        "\(id.uuidString).\(revision.uuidString)"
    }

    private static func save(_ context: ModelContext) throws {
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    private struct SecretSnapshot {
        let key: String
        let local: (store: KeychainStore, data: Data?)
        let synced: (store: KeychainStore, data: Data?)?

        @MainActor
        init(key: String) throws {
            self.key = key
            let localStore = KeychainStore()
            local = (localStore, try localStore.data(for: key))
            synced = WalletStore.synchronizeSecrets ? try? Self.readSynchronizedCopy(for: key) : nil
        }

        func write(_ secrets: CardSecrets) throws {
            let data = try JSONEncoder().encode(secrets)
            var copies = [local]
            if let synced { copies.append(synced) }
            for copy in copies {
                if let existing = copy.data, try JSONDecoder().decode(CardSecrets.self, from: existing) != secrets {
                    throw WalletStoreError.unavailableSecrets
                }
            }
            if local.data == nil { try local.store.set(data, for: key) }
            if let synced, synced.data == nil { try? synced.store.set(data, for: key) }
        }

        func remove() throws {
            try local.store.remove(key)
            if let synced { try synced.store.remove(key) }
        }

        func restore() {
            restore(local)
            if let synced { restore(synced) }
        }

        private func restore(_ snapshot: (store: KeychainStore, data: Data?)) {
            if let data = snapshot.data {
                try? snapshot.store.set(data, for: key)
            } else {
                try? snapshot.store.remove(key)
            }
        }

        private static func readSynchronizedCopy(for key: String) throws -> (KeychainStore, Data?) {
            let store = KeychainStore(synchronizable: true)
            return (store, try store.data(for: key))
        }
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
