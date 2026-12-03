import Foundation
import XCTest
@testable import iWallet

final class CardDraftBackupTests: XCTestCase {
    func testLegacyBackupDraftUsesDefaultsForNewAppearanceFields() throws {
        // A version 1 archive's draft entry before categories and custom backgrounds.
        let legacyDraft = """
        {
          "type": "membership",
          "title": "Fitness Club",
          "issuer": "Community Center",
          "programName": "All Access",
          "memberName": "Alex",
          "memberNumber": "CLUB-123",
          "status": "Active",
          "last4": "",
          "theme": "forest",
          "notes": "",
          "barcodePayload": "CLUB-123",
          "barcodeFormat": "code39",
          "isFavorite": true,
          "displayFields": ["issuer", "memberNumber"]
        }
        """

        let decoded = try JSONDecoder().decode(CardDraft.self, from: Data(legacyDraft.utf8))

        XCTAssertNil(decoded.categoryName)
        XCTAssertNil(decoded.backgroundImage)
        XCTAssertEqual(decoded.design, .classic)
        XCTAssertEqual(decoded.theme, .forest)
        XCTAssertEqual(decoded.title, "Fitness Club")
        XCTAssertEqual(decoded.memberNumber, "CLUB-123")
        XCTAssertEqual(decoded.barcodeFormat, .code39)
        XCTAssertEqual(decoded.displayFields, [.issuer, .memberNumber])
        XCTAssertTrue(decoded.isFavorite)
    }

    func testBackupDraftRoundTripPreservesAppearanceChoices() throws {
        var original = CardDraft()
        original.title = "Cinema Pass"
        original.categoryName = "Entertainment"
        original.design = .contour
        original.backgroundImage = Data([0x01, 0x70, 0xFF])

        let archived = try JSONEncoder().encode(original)
        let restored = try JSONDecoder().decode(CardDraft.self, from: archived)

        XCTAssertEqual(restored.categoryName, original.categoryName)
        XCTAssertEqual(restored.design, original.design)
        XCTAssertEqual(restored.backgroundImage, original.backgroundImage)
    }
}
