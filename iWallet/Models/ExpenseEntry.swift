import Foundation
import SwiftData

enum ExpenseSource: String, Codable, Sendable {
    case manual
    case alert
    case shortcut

    var label: LocalizedStringResource {
        switch self {
        case .manual: "Manual"
        case .alert: "Bank alert"
        case .shortcut: "Shortcut"
        }
    }
}

struct ExpenseDraft: Sendable {
    var title = ""
    var amount: Decimal = .zero
    var currencyCode = "INR"
    var occurredAt = Date.now
    var category = String(localized: "Uncategorized")
    var paymentMethod = String(localized: "Unspecified")
    var book = String(localized: "General")
    var note = ""
    var source: ExpenseSource = .manual
    var sourceReference: String?

    init() {}

    init(entry: ExpenseEntry) {
        self.init(snapshot: entry.snapshot)
    }

    init(snapshot: ExpenseSnapshot) {
        title = snapshot.title
        amount = snapshot.amount
        currencyCode = snapshot.currencyCode
        occurredAt = snapshot.occurredAt
        category = snapshot.category
        paymentMethod = snapshot.paymentMethod
        book = snapshot.book
        note = snapshot.note
        source = snapshot.source
        sourceReference = snapshot.sourceReference
    }
}

@Model
final class ExpenseEntry {
    var id: UUID = UUID()
    var title: String = ""
    var amountStorage: String = "0"
    var currencyCode: String = "INR"
    var occurredAt: Date = Date()
    var category: String = "Uncategorized"
    var paymentMethod: String = "Unspecified"
    var book: String = "General"
    var note: String = ""
    var sourceStorage: String = "manual"
    var sourceReference: String?

    var amount: Decimal {
        get { Decimal(string: amountStorage, locale: Locale(identifier: "en_US_POSIX")) ?? .zero }
        set { amountStorage = NSDecimalNumber(decimal: newValue).stringValue }
    }

    var source: ExpenseSource {
        get { ExpenseSource(rawValue: sourceStorage) ?? .manual }
        set { sourceStorage = newValue.rawValue }
    }

    var snapshot: ExpenseSnapshot {
        ExpenseSnapshot(
            id: id, title: title, amount: amount, currencyCode: currencyCode, occurredAt: occurredAt,
            category: category, paymentMethod: paymentMethod, book: book, note: note, source: source,
            sourceReference: sourceReference
        )
    }

    init(id: UUID = UUID(), draft: ExpenseDraft) {
        self.id = id
        apply(draft)
    }

    func apply(_ draft: ExpenseDraft) {
        title = draft.title
        amount = draft.amount
        currencyCode = draft.currencyCode
        occurredAt = draft.occurredAt
        category = draft.category
        paymentMethod = draft.paymentMethod
        book = draft.book
        note = draft.note
        source = draft.source
        sourceReference = draft.sourceReference
    }
}

struct ExpenseSnapshot: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let title: String
    let amount: Decimal
    let currencyCode: String
    let occurredAt: Date
    let category: String
    let paymentMethod: String
    let book: String
    let note: String
    let source: ExpenseSource
    let sourceReference: String?
}

struct ExpenseFilter {
    var search = ""
    var book: String?
    var category: String?
    var paymentMethod: String?
    var dates: DateInterval?

    func matches(_ expense: ExpenseSnapshot) -> Bool {
        if let dates, expense.occurredAt < dates.start || expense.occurredAt >= dates.end { return false }
        let fields = [(book, expense.book), (category, expense.category), (paymentMethod, expense.paymentMethod)]
        guard fields.allSatisfy({ filter, value in
            filter.map { value.compare($0, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame } ?? true
        }) else { return false }

        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty || [expense.title, expense.book, expense.category, expense.paymentMethod, expense.note]
            .contains { $0.localizedStandardContains(term) }
    }
}

enum ExpenseLedger {
    @MainActor
    static func uniqueSnapshots(from entries: [ExpenseEntry]) -> [ExpenseSnapshot] {
        uniqueEntries(from: entries).map(\.snapshot)
    }

    @MainActor
    static func uniqueEntries(from entries: [ExpenseEntry]) -> [ExpenseEntry] {
        let ordered = entries.sorted {
            if $0.occurredAt == $1.occurredAt { return $0.id.uuidString < $1.id.uuidString }
            return $0.occurredAt > $1.occurredAt
        }
        var ids: Set<UUID> = []
        var references: Set<String> = []
        return ordered.filter { expense in
            guard ids.insert(expense.id).inserted else { return false }
            guard expense.source != .manual, let reference = expense.sourceReference else { return true }
            return references.insert(reference).inserted
        }
    }

    static func totals(for expenses: [ExpenseSnapshot]) -> [String: Decimal] {
        expenses.reduce(into: [:]) { totals, expense in
            totals[expense.currencyCode, default: .zero] += expense.amount
        }
    }
}
