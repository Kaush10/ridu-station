import Foundation
import Testing
@testable import StationCore

struct StationLogTests {
    @Test func accountFailureDropsTheAssociatedValue() throws {
        let failure = try #require(StationLog.HoYoLABFailure(.sessionExpired(retcode: 1_000_000_042)))
        #expect(failure.requiresAccountAction)
        #expect(failure.message(during: .read(.gameRoles)) == "HoYoLAB gameRoles failed (sessionExpired)")
    }

    @Test(arguments: [
        (HoYoLABError.httpError(1_000_000_042), "httpError"),
        (.maintenance(endsAt: Date(timeIntervalSince1970: 1_000_000_042)), "maintenance"),
        (.offline, "offline"),
    ])
    func networkFailureEmitsOnlyTheOperationAndReason(error: HoYoLABError, reason: String) throws {
        let failure = try #require(StationLog.HoYoLABFailure(error))
        #expect(!failure.requiresAccountAction)
        #expect(failure.message(during: .action(.ledgerDetail)) == "HoYoLAB ledgerDetail failed (\(reason))")
    }

    @Test func cancelledRequestsHaveNoFailureMessage() {
        #expect(StationLog.HoYoLABFailure(.cancelled) == nil)
    }
}
