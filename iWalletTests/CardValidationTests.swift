import Foundation
import XCTest
@testable import iWallet

final class CardValidationTests: XCTestCase {
    @MainActor
    func testTitleMustContainVisibleText() {
        var draft = CardDraft()
        draft.title = " \n\t "

        XCTAssertThrowsError(try CardValidation.validate(draft)) {
            XCTAssertEqual($0 as? CardValidationError, .missingTitle)
        }
    }

    @MainActor
    func testCustomCardSupportsMembershipAndBarcodeFields() {
        var draft = CardDraft()
        draft.title = "Athletics Club"
        draft.memberNumber = "CLUB-A19"
        draft.barcodePayload = "iWallet test ticket"
        draft.barcodeFormat = .qr

        XCTAssertNoThrow(try CardValidation.validate(draft))
    }

    @MainActor
    func testBarcodePayloadAndFormatMustBePaired() {
        var draft = CardDraft()
        draft.title = "Athletics Club"
        draft.barcodePayload = "CLUB-A19"

        XCTAssertThrowsError(try CardValidation.validate(draft)) {
            XCTAssertEqual($0 as? CardValidationError, .missingBarcodeFormat)
        }

        draft.barcodePayload = ""
        draft.barcodeFormat = .code39
        XCTAssertThrowsError(try CardValidation.validate(draft)) {
            XCTAssertEqual($0 as? CardValidationError, .missingBarcodePayload)
        }
    }

    @MainActor
    func testPaymentCardAcceptsOnlyFourDigitsForItsNumber() {
        var draft = CardDraft()
        draft.type = .payment
        draft.title = "Travel card"
        draft.last4 = "0194"
        XCTAssertNoThrow(try CardValidation.validate(draft))

        for invalid in ["019", "019A", "01945"] {
            draft.last4 = invalid
            XCTAssertThrowsError(try CardValidation.validate(draft)) {
                XCTAssertEqual($0 as? CardValidationError, .invalidLast4)
            }
        }
    }

    @MainActor
    func testPaymentCardRejectsSensitiveFields() {
        var draft = CardDraft()
        draft.type = .payment
        draft.title = "Travel card"
        draft.last4 = "0194"
        draft.memberNumber = "4242424242424242"

        XCTAssertThrowsError(try CardValidation.validate(draft)) {
            XCTAssertEqual($0 as? CardValidationError, .paymentSecrets)
        }
    }

    @MainActor
    func testPaymentCardAllowsBuiltInDesignButRejectsBackgroundPhoto() {
        var draft = CardDraft()
        draft.type = .payment
        draft.title = "Travel card"
        draft.last4 = "0194"
        draft.design = .satin
        XCTAssertNoThrow(try CardValidation.validate(draft))

        draft.backgroundImage = Data([1])
        XCTAssertThrowsError(try CardValidation.validate(draft)) {
            XCTAssertEqual($0 as? CardValidationError, .paymentSecrets)
        }
    }
}
