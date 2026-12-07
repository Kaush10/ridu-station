import Foundation
import Security

public struct KeychainSecretStorage: SecretStorage {
    public static let service = "StationPublic.hoyolab"

    struct Operations: Sendable {
        var add: @Sendable (CFDictionary) -> OSStatus = { SecItemAdd($0, nil) }
        var update: @Sendable (CFDictionary, CFDictionary) -> OSStatus = { SecItemUpdate($0, $1) }
        var copy: @Sendable (CFDictionary, UnsafeMutablePointer<CFTypeRef?>) -> OSStatus = { SecItemCopyMatching($0, $1) }
        var delete: @Sendable (CFDictionary) -> OSStatus = { SecItemDelete($0) }
    }

    private let operations: Operations

    public init() { self.init(operations: Operations()) }

    init(operations: Operations) {
        self.operations = operations
    }

    public func write(_ secret: Data, account: String) throws(HoYoLABVaultError) {
        var query = baseQuery
        query[kSecAttrAccount as String] = account
        let attributes: [String: Any] = [
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: secret,
        ]
        let status = operations.update(query as CFDictionary, attributes as CFDictionary)
        guard status == errSecItemNotFound else {
            try check(status)
            return
        }
        let add = operations.add(query.merging(attributes) { _, new in new } as CFDictionary)
        if add == errSecDuplicateItem {
            try check(operations.update(query as CFDictionary, attributes as CFDictionary))
        } else {
            try check(add)
        }
    }

    public func read(account: String) throws(HoYoLABVaultError) -> Data? {
        var query = baseQuery
        query[kSecAttrAccount as String] = account
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = operations.copy(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status)
        return result as? Data
    }

    public func remove(account: String) throws(HoYoLABVaultError) {
        var query = baseQuery
        query[kSecAttrAccount as String] = account
        let status = operations.delete(query as CFDictionary)
        if status == errSecItemNotFound { return }
        try check(status)
    }

    public func accounts() throws(HoYoLABVaultError) -> [String] {
        var query = baseQuery
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        var result: CFTypeRef?
        let status = operations.copy(query as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        try check(status)
        let items = result as? [[String: Any]] ?? []
        return items.compactMap { $0[kSecAttrAccount as String] as? String }
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecUseDataProtectionKeychain as String: true,
        ]
    }

    private func check(_ status: OSStatus) throws(HoYoLABVaultError) {
        guard status == errSecSuccess else { throw .keychain(status: status) }
    }
}
