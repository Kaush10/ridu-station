import Foundation
import Synchronization
@testable import StationCore

final class MemorySecretStorage: SecretStorage {
    private let items = Mutex<[String: Data]>([:])

    func write(_ secret: Data, account: String) throws(HoYoLABVaultError) {
        items.withLock { $0[account] = secret }
    }

    func read(account: String) throws(HoYoLABVaultError) -> Data? {
        items.withLock { $0[account] }
    }

    func remove(account: String) throws(HoYoLABVaultError) {
        _ = items.withLock { $0.removeValue(forKey: account) }
    }

    func accounts() throws(HoYoLABVaultError) -> [String] {
        items.withLock { Array($0.keys) }
    }

    func plant(_ text: String, account: String) {
        items.withLock { $0[account] = Data(text.utf8) }
    }

    var everything: Data { items.withLock { $0.values.reduce(Data(), +) } }
}
