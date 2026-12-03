import Foundation
import SwiftData
import XCTest
@testable import iWallet

final class ExpenseAlertTests: XCTestCase {
    func testIndianDebitAlertUsesTransactionAmountAndDiscardsRawMessage() throws {
        let draft = try ExpenseAlertParser.parse(
            "INR 1,02,450.25 spent on HDFC Credit Card 4242 4242 4242 4242 at Golden Onion on 03-DEC-2026. Avl Bal: INR 90.00. Ref No 123456789012.",
            receivedAt: Date(timeIntervalSince1970: 0)
        )

        XCTAssertEqual(draft.amount, try XCTUnwrap(Decimal(string: "102450.25")))
        XCTAssertEqual(draft.currencyCode, "INR")
        XCTAssertEqual(draft.title, "Golden Onion")
        XCTAssertTrue(draft.note.isEmpty)
        XCTAssertEqual(draft.source, .alert)
        XCTAssertEqual(draft.sourceReference?.count, 64)
        XCTAssertFalse(draft.sourceReference?.contains("123456789012") ?? true)
        XCTAssertEqual(Calendar.current.component(.year, from: draft.occurredAt), 2026)
        XCTAssertEqual(Calendar.current.component(.day, from: draft.occurredAt), 3)
    }

    func testRejectsAuthenticationCreditsRefundsAndAmbiguousAmounts() {
        let unsupported = [
            "OTP 123456 for payment of INR 300 from your debit card.",
            "INR 300 credited to your account. Original amount was paid yesterday.",
            "Your INR 300 refund was paid to your card.",
            "INR 300 will be debited tomorrow."
        ]
        for message in unsupported {
            XCTAssertThrowsError(try ExpenseAlertParser.parse(message)) {
                XCTAssertEqual($0 as? ExpenseAlertError, .unsupportedAlert)
            }
        }

        XCTAssertThrowsError(try ExpenseAlertParser.parse("INR 300 and INR 500 spent at Shop.")) {
            XCTAssertEqual($0 as? ExpenseAlertError, .ambiguousAmount)
        }
    }

    @MainActor
    func testReviewedAlertDeduplicatesByTransactionReference() throws {
        let schema = Schema([ExpenseEntry.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let context = container.mainContext

        let result = try ExpenseStore.importAlert("INR 400.00 paid at Shop. UPI Ref No 123456789012", in: context)
        guard case .inserted(let original) = result else { return XCTFail("Expected an expense to be inserted") }

        var reviewed = try ExpenseAlertParser.parse("Rs. 400 debited at Shop. Reference No 123456789012")
        reviewed.title = "Weekly groceries"
        let repeated = try ExpenseStore.importReviewedAlert(reviewed, in: context)
        guard case .duplicate(let existing) = repeated else { return XCTFail("Expected the transaction to match") }
        XCTAssertEqual(existing.id, original.id)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<ExpenseEntry>()), 1)
    }
}
