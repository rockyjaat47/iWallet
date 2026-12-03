import Foundation
import Security

struct KeychainStoreError: LocalizedError, Equatable {
    let status: OSStatus

    var errorDescription: String? {
        String(localized: "The secure card information could not be accessed (Keychain error \(status)).")
    }
}

struct KeychainStore {
    var service = "app.iwallet.card.secrets"
    var synchronizable = false

    func set(_ data: Data, for key: String) throws {
        let query = query(for: key)
        let attributes = [kSecValueData as String: data]
        let update = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw KeychainStoreError(status: update) }

        var newItem = query
        newItem[kSecValueData as String] = data
        newItem[kSecAttrAccessible as String] = synchronizable
            ? kSecAttrAccessibleAfterFirstUnlock : kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let add = SecItemAdd(newItem as CFDictionary, nil)
        if add == errSecDuplicateItem {
            try check(SecItemUpdate(query as CFDictionary, attributes as CFDictionary))
        } else {
            try check(add)
        }
    }

    func data(for key: String) throws -> Data? {
        var query = query(for: key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status)
        guard let data = result as? Data else { throw KeychainStoreError(status: errSecDecode) }
        return data
    }

    func remove(_ key: String) throws {
        let status = SecItemDelete(query(for: key) as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    private func query(for key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecAttrSynchronizable as String: synchronizable
        ]
    }

    private func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw KeychainStoreError(status: status) }
    }
}
