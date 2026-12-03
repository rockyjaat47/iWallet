import Foundation
import SwiftData
import XCTest
@testable import iWallet

@MainActor
final class OrderFeedTests: XCTestCase {
    func testFirstPageIsBoundedAndNextPageContinuesNewestFirst() async throws {
        let container = try WalletConfiguration.makeContainer(cloud: false, inMemory: true)
        let count = OrderFeed.pageSize + 5
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        for position in 0..<count {
            container.mainContext.insert(WalletOrder(
                merchant: "Order \(position)",
                date: date.addingTimeInterval(TimeInterval(position))
            ))
        }
        try container.mainContext.save()
        let locale = Locale(identifier: "en_US")

        let first = try await OrderFeed.load(from: container, term: "", locale: locale)
        let offset = try XCTUnwrap(first.nextOffset)
        let next = try await OrderFeed.load(from: container, term: "", locale: locale, offset: offset)

        XCTAssertEqual(first.rows.count, OrderFeed.pageSize)
        XCTAssertEqual(next.rows.count, 5)
        XCTAssertNil(next.nextOffset)
        XCTAssertEqual((first.rows + next.rows).map(\.merchant), (0..<count).reversed().map { "Order \($0)" })
    }

    func testSearchesAllFieldsAndFindsOrdersBeyondFirstPage() async throws {
        let container = try WalletConfiguration.makeContainer(cloud: false, inMemory: true)
        let date = Date(timeIntervalSince1970: 1_600_000_000)
        let early = WalletOrder(
            merchant: "Cobalt Market",
            date: date,
            amount: Decimal(6985) / 100,
            currencyCode: "USD",
            status: .shipped,
            trackingNote: "Carrier 36492"
        )
        let id = early.id
        container.mainContext.insert(early)
        for position in 0...OrderFeed.pageSize {
            container.mainContext.insert(WalletOrder(
                merchant: "Newer Merchant",
                date: date.addingTimeInterval(TimeInterval(position + 1) * 365 * 24 * 60 * 60)
            ))
        }
        try container.mainContext.save()
        let locale = Locale(identifier: "en_US")
        let formattedDate = date.formatted(.dateTime.year().month(.abbreviated).day().locale(locale))
        let terms = ["cobalt", "36492", String(localized: OrderStatus.shipped.label), "69.85", formattedDate]

        for term in terms {
            let page = try await OrderFeed.load(from: container, term: term, locale: locale)
            XCTAssertEqual(page.rows.map(\.id), [id], "Failed to match \(term)")
            XCTAssertNil(page.nextOffset)
        }
    }
}
