import Foundation

public struct PublicKeychainVault: Sendable {
    private let storage: any SecretStorage

    public init(storage: any SecretStorage = KeychainSecretStorage()) {
        self.storage = storage
    }

    public func save(_ jar: HoYoLABCookieJar) throws(HoYoLABVaultError) {
        try setStoredData(jar.storedForm, for: jar.accountID)
    }

    public func load(_ account: HoYoLABAccountID) throws(HoYoLABVaultError) -> HoYoLABCookieJar? {
        guard let stored = try storedData(for: account) else { return nil }
        guard let jar = HoYoLABCookieJar(storedForm: stored), jar.accountID == account else {
            StationLog.record(.auth(.vaultEntryUnreadable))
            throw .unreadable(account)
        }
        return jar
    }

    func storedData(for account: HoYoLABAccountID) throws(HoYoLABVaultError) -> Data? {
        do {
            return try storage.read(account: account.rawValue)
        } catch {
            StationLog.record(.auth(.vaultReadFailed))
            throw error
        }
    }

    func setStoredData(_ data: Data?, for account: HoYoLABAccountID) throws(HoYoLABVaultError) {
        if let data {
            try storage.write(data, account: account.rawValue)
        } else {
            try storage.remove(account: account.rawValue)
        }
    }

    public func accounts() throws(HoYoLABVaultError) -> [HoYoLABAccountID] {
        try storage.accounts().compactMap(HoYoLABAccountID.init(rawValue:)).sorted { $0.rawValue < $1.rawValue }
    }

    public func remove(_ account: HoYoLABAccountID) throws(HoYoLABVaultError) {
        try setStoredData(nil, for: account)
    }
}
