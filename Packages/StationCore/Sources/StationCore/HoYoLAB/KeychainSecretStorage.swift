import Foundation
import Security

public struct KeychainSecretStorage: SecretStorage {
    public static let service = "StationPublic.hoyolab"

    public init() {}

    public func write(_ secret: Data, account: String) throws(HoYoLABVaultError) {
        try remove(account: account)
        var query = baseQuery
        query[kSecAttrAccount as String] = account
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        query[kSecValueData as String] = secret
        try check(SecItemAdd(query as CFDictionary, nil))
    }

    public func read(account: String) throws(HoYoLABVaultError) -> Data? {
        var query = baseQuery
        query[kSecAttrAccount as String] = account
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status)
        return result as? Data
    }

    public func remove(account: String) throws(HoYoLABVaultError) {
        var query = baseQuery
        query[kSecAttrAccount as String] = account
        let status = SecItemDelete(query as CFDictionary)
        if status == errSecItemNotFound { return }
        try check(status)
    }

    public func accounts() throws(HoYoLABVaultError) -> [String] {
        var query = baseQuery
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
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
