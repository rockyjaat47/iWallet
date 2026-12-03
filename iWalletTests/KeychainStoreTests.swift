import Foundation
import XCTest
@testable import iWallet

final class KeychainStoreTests: XCTestCase {
    func testWriteReadUpdateAndRemove() throws {
        let store = KeychainStore(service: "app.iwallet.tests.\(UUID().uuidString)")
        let key = "membership"
        defer { try? store.remove(key) }
        XCTAssertNil(try store.data(for: key))

        let original = Data([0, 1, 128, 255])
        try store.set(original, for: key)
        XCTAssertEqual(try store.data(for: key), original)

        let updated = Data("Card member 0068".utf8)
        try store.set(updated, for: key)
        XCTAssertEqual(try store.data(for: key), updated)

        try store.remove(key)
        XCTAssertNil(try store.data(for: key))
        XCTAssertNoThrow(try store.remove(key))
    }

    func testServicesKeepIdenticalKeysSeparate() throws {
        let namespace = "app.iwallet.tests.\(UUID().uuidString)"
        let first = KeychainStore(service: namespace + ".first")
        let second = KeychainStore(service: namespace + ".second")
        let key = "shared-key"
        defer {
            try? first.remove(key)
            try? second.remove(key)
        }

        let distinctValue = Data([0xAE])
        try first.set(distinctValue, for: key)
        XCTAssertEqual(try first.data(for: key), distinctValue)
        XCTAssertNil(try second.data(for: key))
    }
}
