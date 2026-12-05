import Foundation

public enum HoYoLABVaultError: Error, Hashable, Sendable {
    case keychain(status: Int32)
    case unreadable(HoYoLABAccountID)
}

public protocol SecretStorage: Sendable {
    func write(_ secret: Data, account: String) throws(HoYoLABVaultError)
    func read(account: String) throws(HoYoLABVaultError) -> Data?
    func remove(account: String) throws(HoYoLABVaultError)
    func accounts() throws(HoYoLABVaultError) -> [String]
}
