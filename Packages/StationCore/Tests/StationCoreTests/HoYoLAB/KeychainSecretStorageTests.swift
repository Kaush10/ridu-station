import Foundation
import Security
import Synchronization
import Testing
@testable import StationCore

struct KeychainSecretStorageTests {
    @Test func aFailedReplacementLeavesThePreviousSessionReadable() throws {
        let security = FakeKeychain()
        let vault = PublicKeychainVault(storage: KeychainSecretStorage(operations: security.operations))
        let old = try VaultTests().jar("200000042", token: "unit-old")
        let new = try VaultTests().jar("200000042", token: "unit-new")
        try vault.save(old)
        try #require(try vault.load(old.accountID) == old)

        security.state.withLock { $0.refusesWrites = true }
        #expect(throws: HoYoLABVaultError.keychain(status: errSecInteractionNotAllowed)) { try vault.save(new) }
        #expect(try vault.load(old.accountID) == old)

        security.state.withLock { $0.refusesWrites = false }
        try vault.save(new)
        #expect(try vault.load(old.accountID) == new)
    }
}

private final class FakeKeychain: Sendable {
    struct State {
        var data: Data?
        var refusesWrites = false
    }

    let state = Mutex(State())

    var operations: KeychainSecretStorage.Operations {
        .init(add: { attributes in
            self.state.withLock {
                guard !$0.refusesWrites else { return errSecInteractionNotAllowed }
                guard $0.data == nil else { return errSecDuplicateItem }
                $0.data = (attributes as NSDictionary)[kSecValueData] as? Data
                return errSecSuccess
            }
        }, update: { _, attributes in
            self.state.withLock {
                guard $0.data != nil else { return errSecItemNotFound }
                guard !$0.refusesWrites else { return errSecInteractionNotAllowed }
                $0.data = (attributes as NSDictionary)[kSecValueData] as? Data
                return errSecSuccess
            }
        }, copy: { _, result in
            guard let data = self.state.withLock({ $0.data }) else { return errSecItemNotFound }
            result.pointee = data as NSData
            return errSecSuccess
        }, delete: { _ in
            self.state.withLock {
                guard $0.data != nil else { return errSecItemNotFound }
                $0.data = nil
                return errSecSuccess
            }
        })
    }
}
