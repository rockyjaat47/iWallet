import Foundation
import SwiftData

/// An immutable list row can cross the fetch task boundary without sharing a SwiftData model.
struct OrderListRow: Identifiable, Sendable {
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

    func matches(_ term: String, locale: Locale) -> Bool {
        if merchant.localizedStandardContains(term) || trackingNote.localizedStandardContains(term) {
            return true
        }
        if String(localized: status.label).localizedStandardContains(term) {
            return true
        }
        if amount.formatted(.currency(code: currencyCode).locale(locale)).localizedStandardContains(term) {
            return true
        }
        return date.formatted(.dateTime.year().month(.abbreviated).day().locale(locale))
            .localizedStandardContains(term)
    }
}

struct OrderPage: Sendable {
    let rows: [OrderListRow]
    let nextOffset: Int?
}

enum OrderFeed {
    static let pageSize = 40
    private static let batchSize = 120

    static func load(
        from container: ModelContainer,
        term: String,
        locale: Locale,
        offset: Int = 0
    ) async throws -> OrderPage {
        let read = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let context = ModelContext(container)
            if term.isEmpty {
                let records = try fetch(in: context, offset: offset, limit: pageSize + 1)
                let rows = records.prefix(pageSize).map(OrderListRow.init)
                return OrderPage(rows: rows, nextOffset: records.count > pageSize ? offset + rows.count : nil)
            }

            var rows: [OrderListRow] = []
            var cursor = offset
            while true {
                try Task.checkCancellation()
                let records = try fetch(in: context, offset: cursor, limit: batchSize)
                for record in records {
                    try Task.checkCancellation()
                    let row = OrderListRow(record)
                    if row.matches(term, locale: locale) {
                        if rows.count == pageSize {
                            return OrderPage(rows: rows, nextOffset: cursor)
                        }
                        rows.append(row)
                    }
                    cursor += 1
                }
                if records.count < batchSize {
                    return OrderPage(rows: rows, nextOffset: nil)
                }
            }
        }

        return try await withTaskCancellationHandler {
            try await read.value
        } onCancel: {
            read.cancel()
        }
    }

    private static func fetch(in context: ModelContext, offset: Int, limit: Int) throws -> [WalletOrder] {
        var descriptor = FetchDescriptor<WalletOrder>(
            sortBy: [SortDescriptor(\WalletOrder.date, order: .reverse), SortDescriptor(\WalletOrder.merchant)]
        )
        descriptor.fetchOffset = offset
        descriptor.fetchLimit = limit
        return try context.fetch(descriptor)
    }
}
