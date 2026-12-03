import Foundation
import SwiftData

enum ExpenseStoreError: LocalizedError, Equatable {
    case missingTitle
    case invalidAmount
    case invalidCurrency
    case oversizedText
    case sensitiveText
    case invalidAlertReference
    case duplicateAlert

    var errorDescription: String? {
        switch self {
        case .missingTitle: String(localized: "Enter a name for this expense.")
        case .invalidAmount: String(localized: "Enter an amount greater than zero.")
        case .invalidCurrency: String(localized: "Enter a three-letter currency code, such as INR.")
        case .oversizedText: String(localized: "Shorten the expense details and try again.")
        case .sensitiveText: String(localized: "Remove full payment numbers and security codes from the expense details.")
        case .invalidAlertReference: String(localized: "Review the bank alert again before saving it.")
        case .duplicateAlert: String(localized: "This bank alert has already been added.")
        }
    }
}

enum ExpenseImportResult {
    case inserted(ExpenseEntry)
    case duplicate(ExpenseEntry)
}

@MainActor
enum ExpenseStore {
    static func upsert(
        _ draft: ExpenseDraft, editing: ExpenseEntry? = nil, in context: ModelContext
    ) throws -> ExpenseEntry {
        var candidate = draft
        if let editing {
            candidate.source = editing.source
            candidate.sourceReference = editing.sourceReference
        }
        let draft = try normalized(candidate)
        if editing == nil, try existingEntry(reference: draft.sourceReference, in: context) != nil {
            throw ExpenseStoreError.duplicateAlert
        }
        let expense: ExpenseEntry
        if let editing {
            expense = editing
            expense.apply(draft)
        } else {
            expense = ExpenseEntry(draft: draft)
            context.insert(expense)
        }
        try save(context)
        return expense
    }

    static func delete(_ expense: ExpenseEntry, in context: ModelContext) throws {
        let reference: String? = expense.source == .manual ? nil : expense.sourceReference
        if let reference {
            for duplicate in try context.fetch(entries(matching: reference)) {
                context.delete(duplicate)
            }
        } else {
            context.delete(expense)
        }
        try save(context)
    }

    static func importAlert(
        _ input: String, receivedAt: Date = .now, in context: ModelContext
    ) throws -> ExpenseImportResult {
        let draft = try ExpenseAlertParser.parse(input, receivedAt: receivedAt)
        return try importReviewedAlert(draft, in: context)
    }

    static func importReviewedAlert(_ draft: ExpenseDraft, in context: ModelContext) throws -> ExpenseImportResult {
        guard draft.source == .alert else { throw ExpenseStoreError.invalidAlertReference }
        return try importPrepared(draft, in: context)
    }

    static func importShortcut(_ draft: ExpenseDraft, in context: ModelContext) throws -> ExpenseImportResult {
        guard draft.source == .shortcut else { throw ExpenseStoreError.invalidAlertReference }
        return try importPrepared(draft, in: context)
    }

    private static func importPrepared(_ draft: ExpenseDraft, in context: ModelContext) throws -> ExpenseImportResult {
        let draft = try normalized(draft)
        if let existing = try existingEntry(reference: draft.sourceReference, in: context) {
            return .duplicate(existing)
        }
        let expense = ExpenseEntry(draft: draft)
        context.insert(expense)
        try save(context)
        return .inserted(expense)
    }

    static func normalized(_ input: ExpenseDraft) throws -> ExpenseDraft {
        var draft = input
        draft.title = trim(draft.title)
        draft.category = trim(draft.category)
        draft.paymentMethod = trim(draft.paymentMethod)
        draft.book = trim(draft.book)
        draft.note = trim(draft.note)
        draft.currencyCode = trim(draft.currencyCode).uppercased()

        guard !draft.title.isEmpty else { throw ExpenseStoreError.missingTitle }
        guard !draft.amount.isNaN, draft.amount > .zero else { throw ExpenseStoreError.invalidAmount }
        guard draft.currencyCode.utf8.count == 3,
              draft.currencyCode.utf8.allSatisfy({ (65...90).contains($0) }) else {
            throw ExpenseStoreError.invalidCurrency
        }

        let labels = [draft.title, draft.book, draft.category, draft.paymentMethod]
        guard labels.allSatisfy({ $0.utf8.count <= 512 }), draft.note.utf8.count <= 8_192 else {
            throw ExpenseStoreError.oversizedText
        }
        guard (labels + [draft.note]).allSatisfy({ !ExpenseText.containsSensitiveFinancialData($0) }) else {
            throw ExpenseStoreError.sensitiveText
        }

        if draft.category.isEmpty { draft.category = String(localized: "Uncategorized") }
        if draft.paymentMethod.isEmpty { draft.paymentMethod = String(localized: "Unspecified") }
        if draft.book.isEmpty { draft.book = String(localized: "General") }

        if draft.source == .alert || (draft.source == .shortcut && draft.sourceReference != nil) {
            guard let reference = draft.sourceReference?.lowercased(), reference.utf8.count == 64,
                  reference.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
                throw ExpenseStoreError.invalidAlertReference
            }
            draft.sourceReference = reference
        } else {
            draft.sourceReference = nil
        }
        return draft
    }

    private static func existingEntry(reference: String?, in context: ModelContext) throws -> ExpenseEntry? {
        guard let reference else { return nil }
        var descriptor = entries(matching: reference)
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private static func entries(matching reference: String) -> FetchDescriptor<ExpenseEntry> {
        let storedReference: String? = reference
        let predicate = #Predicate<ExpenseEntry> { $0.sourceReference == storedReference }
        return FetchDescriptor(predicate: predicate)
    }

    private static func save(_ context: ModelContext) throws {
        do {
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    private static func trim(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
    }
}

enum ExpenseText {
    static func containsSensitiveFinancialData(_ value: String) -> Bool {
        let cardNumber = #"\p{Nd}(?:[\s.\-–]*\p{Nd}){12,}"#
        let securityCode = #"(?i)\b(?:cvv2?|cvc2?|cid|security code|otp|one.time password)\s*[:=\-]?\s*\p{Nd}{3,10}\b"#
        return value.range(of: cardNumber, options: .regularExpression) != nil
            || value.range(of: securityCode, options: .regularExpression) != nil
    }
}
