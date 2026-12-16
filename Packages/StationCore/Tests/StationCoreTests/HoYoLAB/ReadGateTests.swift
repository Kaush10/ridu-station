import Foundation
import Testing
@testable import StationCore

struct ReadGateTests {
    let now = HoYoLABFixtures.fixtureNow

    @Test(arguments: [
        (HoYoLABError.sessionExpired(retcode: -100), true),
        (.captchaRequired(retcode: 1034), true),
        (.chroniclePrivate(retcode: 10102), true),
        (.rateLimited, false),
        (.offline, false),
        (.maintenance(endsAt: nil), false),
        (.httpError(500), false),
        (.decodeError, false),
    ])
    func failuresEitherWaitForYouOrForTheClock(error: HoYoLABError, waitsForYou: Bool) {
        let gate = HoYoLABReadGate.open.on(.readFailed(error, at: now))
        #expect(!gate.allowsBackgroundRead(at: now))
        #expect(gate.allowsBackgroundRead(at: now.addingTimeInterval(86_400)) == !waitsForYou)
        #expect(gate.on(.youRetried) == .open)
    }

    @Test func retryTimesFollowTheFailure() {
        #expect(HoYoLABReadGate.open.on(.readFailed(.rateLimited, at: now)) == .retryLater(.rateLimited, at: now.addingTimeInterval(900)))
        #expect(HoYoLABReadGate.open.on(.readFailed(.offline, at: now)) == .retryLater(.offline, at: now.addingTimeInterval(300)))
        #expect(HoYoLABReadGate.open.on(.readFailed(.httpError(500), at: now))
            == .retryLater(.httpError(500), at: now.addingTimeInterval(1_800)))
        let endsAt = now.addingTimeInterval(7_200)
        #expect(HoYoLABReadGate.open.on(.readFailed(.maintenance(endsAt: endsAt), at: now))
            == .retryLater(.maintenance(endsAt: endsAt), at: endsAt))
    }

    @Test func aSuccessfulReadReopensTheGate() {
        let waiting = HoYoLABReadGate.open.on(.readFailed(.offline, at: now))
        #expect(waiting.allowsBackgroundRead(at: now.addingTimeInterval(300)))
        #expect(waiting.on(.readSucceeded) == .open)
    }

    /// The wait is saved, so one stamped while the phone's clock ran ahead would block reads until that date.
    @Test(arguments: [HoYoLABError.rateLimited, .offline, .maintenance(endsAt: nil), .httpError(500), .decodeError])
    func aWaitStampedByAClockThatRanAheadEndsOnceTheClockIsSetRight(error: HoYoLABError) {
        let ahead = now.addingTimeInterval(30 * 86_400)
        let gate = HoYoLABReadGate.open.on(.readFailed(error, at: ahead))
        #expect(!gate.allowsBackgroundRead(at: ahead))
        #expect(gate.allowsBackgroundRead(at: now))
    }

    @Test func gatePersistsAsJSON() throws {
        let gate = HoYoLABReadGate.paused(.captchaRequired(retcode: 1034), since: now)
        #expect(try JSONDecoder().decode(HoYoLABReadGate.self, from: JSONEncoder().encode(gate)) == gate)
    }

    @Test func cancellationLeavesGateUnchanged() {
        #expect(HoYoLABReadGate.open.on(.readFailed(.cancelled, at: now)) == .open)
        let paused = HoYoLABReadGate.paused(.sessionExpired(retcode: -100), since: now)
        #expect(paused.on(.readFailed(.cancelled, at: now.addingTimeInterval(60))) == paused)
        let waiting = HoYoLABReadGate.retryLater(.offline, at: now.addingTimeInterval(300))
        #expect(waiting.on(.readFailed(.cancelled, at: now.addingTimeInterval(60))) == waiting)
    }
}
