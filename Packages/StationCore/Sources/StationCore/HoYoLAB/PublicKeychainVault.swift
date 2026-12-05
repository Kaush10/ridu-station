import Foundation

public struct PublicKeychainVault: Sendable {
    private let storage: any SecretStorage

    public init(storage: any SecretStorage = KeychainSecretStorage()) {
        self.storage = storage
    }

    public func save(_ jar: HoYoLABCookieJar) throws(HoYoLABVaultError) {
        try storage.write(jar.storedForm, account: jar.accountID.rawValue)
    }

    public func load(_ account: HoYoLABAccountID) throws(HoYoLABVaultError) -> HoYoLABCookieJar? {
        guard let stored = try storage.read(account: account.rawValue) else { return nil }
        guard let jar = HoYoLABCookieJar(storedForm: stored), jar.accountID == account else {
            throw .unreadable(account)
        }
        return jar
    }

    public func accounts() throws(HoYoLABVaultError) -> [HoYoLABAccountID] {
        try storage.accounts().compactMap(HoYoLABAccountID.init(rawValue:)).sorted { $0.rawValue < $1.rawValue }
    }

    public func remove(_ account: HoYoLABAccountID) throws(HoYoLABVaultError) {
        try storage.remove(account: account.rawValue)
    }
}
