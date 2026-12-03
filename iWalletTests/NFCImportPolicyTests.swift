import CoreNFC
import XCTest
@testable import iWallet

final class NFCImportPolicyTests: XCTestCase {
    func testDeduplicatesSupportedTextAndWebsiteRecords() throws {
        let text = try textRecord("  Museum day pass  ")
        let website = try websiteRecord("https://example.org/visiting")
        let message = NFCNDEFMessage(records: [text, website, text])

        XCTAssertEqual(NFCImportPolicy.content(from: [message]), [
            NFCImportContent(kind: .text, value: "Museum day pass"),
            NFCImportContent(kind: .website, value: "https://example.org/visiting")
        ])
    }

    func testRejectsBinaryRecordsAndNonWebSchemes() throws {
        let binaryRecord = NFCNDEFPayload(
            format: .media, type: Data("application/octet-stream".utf8),
            identifier: Data(), payload: Data([0x00, 0xFF])
        )
        XCTAssertNil(NFCImportPolicy.content(from: binaryRecord))
        XCTAssertNil(NFCImportPolicy.content(from: try websiteRecord("mailto:info@example.org")))
        XCTAssertNil(NFCImportPolicy.content(from: try textRecord("example-app://credential")))
    }

    func testRejectsRecognizablePaymentAndCredentialValues() throws {
        XCTAssertNil(NFCImportPolicy.content(from: try textRecord("4111 1111 1111 1111")))
        XCTAssertNil(NFCImportPolicy.content(from: try textRecord("CVV: 123")))
        XCTAssertNil(NFCImportPolicy.content(from: try websiteRecord("https://user:secret@example.org")))
        XCTAssertNil(NFCImportPolicy.content(from: try websiteRecord("https://example.org/?access_token=example")))
    }

    private func textRecord(_ text: String) throws -> NFCNDEFPayload {
        try XCTUnwrap(NFCNDEFPayload.wellKnownTypeTextPayload(string: text, locale: Locale(identifier: "en")))
    }

    private func websiteRecord(_ address: String) throws -> NFCNDEFPayload {
        let url = try XCTUnwrap(URL(string: address))
        return try XCTUnwrap(NFCNDEFPayload.wellKnownTypeURIPayload(url: url))
    }
}
