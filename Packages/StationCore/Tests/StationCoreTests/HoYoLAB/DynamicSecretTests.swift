import Foundation
import Testing
@testable import StationCore

struct DynamicSecretTests {
    @Test func signsTheHandComputedVector() {
        let secret = HoYoLABDynamicSecret(now: { Date(timeIntervalSince1970: 1_796_395_260) }, nonce: { 0x0A1B2C })
        #expect(secret.header() == "1796395260,0a1b2c,b69ac2381695bc506210795a20d05bb0")
    }

    @Test func nonceIsSixLowercaseHexDigits() {
        let secret = HoYoLABDynamicSecret(now: { Date(timeIntervalSince1970: 1_796_395_260.9) }, nonce: { 0xFFFF_FFFF })
        let parts = secret.header().split(separator: ",")
        #expect(parts[0] == "1796395260")
        #expect(parts[1] == "ffffff")
        #expect(parts[2].count == 32)
    }
}
