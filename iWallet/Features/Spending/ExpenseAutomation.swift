import AppIntents
import CryptoKit
import Foundation
import SwiftData

enum ExpenseAutomation {
    static let preferenceKey = "wallet.spending.automation"
}

struct RecordWalletExpenseIntent: AppIntent {
    static let title: LocalizedStringResource = "Record iWallet Expense"
    static let description = IntentDescription("Records a transaction you send from your own Shortcut or Wallet automation.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Amount")
    var amount: Double

    @Parameter(title: "Currency Code")
    var currencyCode: String?

    @Parameter(title: "Merchant")
    var merchant: String?

    @Parameter(title: "Transaction Date")
    var transactionDate: Date?

    @Parameter(title: "Category")
    var category: String?

    @Parameter(title: "Payment Method")
    var paymentMethod: String?

    @Parameter(title: "Book")
    var book: String?

    @Parameter(title: "Transaction Reference")
    var transactionReference: String?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard UserDefaults.standard.bool(forKey: ExpenseAutomation.preferenceKey) else {
            throw AutomationError.disabled
        }
        guard amount.isFinite, amount > 0,
              let value = Decimal(string: String(amount), locale: Locale(identifier: "en_US_POSIX")) else {
            throw AutomationError.invalidAmount
        }

        var draft = ExpenseDraft()
        draft.amount = value
        draft.source = .shortcut
        draft.occurredAt = transactionDate ?? .now
        draft.title = nonempty(merchant) ?? String(localized: "Wallet transaction")
        if let code = nonempty(currencyCode) { draft.currencyCode = code }
        if let value = nonempty(category) { draft.category = value }
        if let value = nonempty(paymentMethod) { draft.paymentMethod = value }
        if let value = nonempty(book) { draft.book = value }
        if let token = nonempty(transactionReference) {
            guard token.utf8.count <= 512 else { throw AutomationError.invalidReference }
            draft.sourceReference = SHA256.hash(data: Data(("expense-shortcut:" + token).utf8))
                .map { String(format: "%02x", $0) }.joined()
        }

        let context: ModelContext
        if let container = WalletConfiguration.activeContainer {
            context = container.mainContext
        } else {
            let cloud = UserDefaults.standard.bool(forKey: WalletConfiguration.cloudPreferenceKey)
            context = try WalletConfiguration.makeContainer(cloud: cloud).mainContext
        }
        switch try ExpenseStore.importShortcut(draft, in: context) {
        case .inserted:
            return .result(dialog: "Expense saved in iWallet.")
        case .duplicate:
            return .result(dialog: "That transaction is already in iWallet.")
        }
    }

    private func nonempty(_ input: String?) -> String? {
        guard let value = input?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }

    private enum AutomationError: LocalizedError {
        case disabled, invalidAmount, invalidReference

        var errorDescription: String? {
            switch self {
            case .disabled: String(localized: "Enable Shortcuts recording in iWallet Spending before running this action.")
            case .invalidAmount: String(localized: "Enter a positive transaction amount.")
            case .invalidReference: String(localized: "The transaction reference is too long.")
            }
        }
    }
}
