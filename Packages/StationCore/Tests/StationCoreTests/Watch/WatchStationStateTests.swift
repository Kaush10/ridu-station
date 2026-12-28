import Foundation
import StationCore
import Testing

struct WatchStationStateTests {
    typealias State = WatchStationState
    private let requestID = UUID()
    private let now = WatchSamples.after(minutes: 1)

    @Test func theFirstSnapshotIsShownSavedAndReloaded() {
        var state = State(snapshot: nil)
        let sent = WatchSamples.snapshot()

        let effects = state.receive(sent)

        #expect(effects == [.persist(sent)])
        #expect(state.snapshot == sent)
    }

    @Test func anOlderOrRepeatedSnapshotChangesNothing() {
        let current = WatchSamples.snapshot(syncedAt: WatchSamples.after(minutes: 10))
        var state = State(snapshot: current)

        let older = state.receive(WatchSamples.snapshot(syncedAt: WatchSamples.after(minutes: 3)))
        let repeated = state.receive(current)

        #expect(older == [])
        #expect(repeated == [])
        #expect(state.snapshot == current)
    }

    @Test func revisionsTakePrecedenceOverAClockCorrectionAndLegacyMessages() {
        let cached = WatchSamples.snapshot(syncedAt: WatchSamples.after(minutes: 10))
        var state = State(snapshot: cached)
        let first = WatchSamples.snapshot(syncedAt: WatchSamples.after(minutes: 5), revision: 1)
        let corrected = WatchSamples.snapshot(battery: nil, revision: 2)

        #expect(state.receive(first) == [.persist(first)])
        #expect(state.receive(corrected) == [.persist(corrected)])
        #expect(state.receive(first).isEmpty)
        #expect(state.receive(cached).isEmpty)
        #expect(state.snapshot == corrected)
    }

    @Test func theCheckInIsOfferedOnlyWhileTodayIsUnsigned() {
        let unsigned = State(snapshot: WatchSamples.snapshot(dailies: WatchSamples.dailies(signed: false, canClaim: true)))
        let unknown = State(snapshot: WatchSamples.snapshot(dailies: WatchSamples.dailies(signed: nil, canClaim: true)))
        let signed = State(snapshot: WatchSamples.snapshot(dailies: WatchSamples.dailies(signed: true, canClaim: true)))
        let closed = State(snapshot: WatchSamples.snapshot(dailies: WatchSamples.dailies(signed: false, canClaim: false)))

        #expect(unsigned.offersClaim(at: now))
        #expect(unknown.offersClaim(at: now))
        #expect(!signed.offersClaim(at: now))
        #expect(!closed.offersClaim(at: now))
        #expect(!unsigned.offersClaim(at: WatchSamples.after(minutes: 600)), "yesterday's dailies after the reset")
        #expect(!State(snapshot: WatchSamples.snapshot(dailies: nil)).offersClaim(at: now))
        #expect(!State(snapshot: nil).offersClaim(at: now))
    }

    @Test func aClockRollbackCannotOfferTomorrowsCheckIn() throws {
        let snapshot = WatchSamples.snapshot(battery: nil)
        let reset = try #require(snapshot.dailies?.resetsAt)
        let start = reset.addingTimeInterval(-86_400)
        let previousDay = start.addingTimeInterval(-1)
        let state = State(snapshot: snapshot)

        #expect(!state.offersClaim(at: previousDay))
        #expect(state.offersClaim(at: start))
        #expect(WatchTimeline.smartStack(snapshot, from: previousDay).dates.contains(start))
    }

    @Test func onlyOneClaimIsInFlight() {
        var state = State(snapshot: WatchSamples.snapshot())

        let first = state.startClaim(for: WatchSamples.uid, at: now, requestID: requestID)
        let second = state.startClaim(for: WatchSamples.uid, at: now, requestID: requestID)

        #expect(first)
        #expect(!second)
        #expect(state.claim == .sending)
    }

    @Test func tappingTheOldAccountsButtonAfterASyncDoesNotStartAClaim() throws {
        let previousUID = try #require(GameUID(rawValue: "1000000099"))
        var state = State(snapshot: WatchSamples.snapshot())

        let stale = state.startClaim(for: previousUID, at: now, requestID: requestID)
        #expect(!stale)
        #expect(state.claim == .ready)
        let current = state.startClaim(for: WatchSamples.uid, at: now, requestID: requestID)
        #expect(current)
    }

    @Test(arguments: [true, false])
    func aClaimTheIPhoneConfirmsSavesItsSnapshotAndTapsSuccess(alreadySigned: Bool) {
        var state = State(snapshot: WatchSamples.snapshot())
        let signed = WatchSamples.snapshot(syncedAt: WatchSamples.after(minutes: 2),
                                           dailies: WatchSamples.dailies(signed: true, canClaim: false))
        _ = state.startClaim(for: WatchSamples.uid, at: now, requestID: requestID)

        let effects = state.finishClaim(alreadySigned ? .alreadyClaimed(signed) : .claimed(signed), requestID: requestID)

        #expect(effects == [.persist(signed), .haptic(success: true)])
        #expect(state.claim == .claimed)
        #expect(state.snapshot == signed)
        #expect(!state.offersClaim(at: now))
    }

    @Test(arguments: [
        (WatchCommandResult?.none, "Open on iPhone"),
        (.accountMismatch, "Account changed. Sync with iPhone"),
        (.requiresPhone(reason: "Sign in again on iPhone"), "Sign in again on iPhone"),
        (.failed(message: "Check-in didn't finish"), "Check-in didn't finish"),
    ])
    func aRefusedClaimKeepsTheSnapshotAndSaysWhy(result: WatchCommandResult?, message: String) {
        let before = WatchSamples.snapshot()
        var state = State(snapshot: before)
        _ = state.startClaim(for: WatchSamples.uid, at: now, requestID: requestID)

        let effects = state.finishClaim(result, requestID: requestID)

        #expect(effects == [.haptic(success: false)])
        #expect(state.claim == .failed(message))
        #expect(state.snapshot == before)
        let retried = state.startClaim(for: WatchSamples.uid, at: now, requestID: requestID)
        #expect(retried, "the player can try again")
    }

    @Test func aLateReplyAfterTheClaimSettledIsIgnored() {
        var state = State(snapshot: WatchSamples.snapshot())
        _ = state.startClaim(for: WatchSamples.uid, at: now, requestID: requestID)
        _ = state.finishClaim(nil, requestID: requestID)

        let late = state.finishClaim(.claimed(WatchSamples.snapshot(syncedAt: now)), requestID: requestID)

        #expect(late == [])
        #expect(state.claim == .failed("Open on iPhone"))
    }

    @Test func aReplyForAnotherProfileCannotReplaceTheClaimingAccount() throws {
        let before = WatchSamples.snapshot()
        var state = State(snapshot: before)
        let started = state.startClaim(for: WatchSamples.uid, at: now, requestID: requestID)
        #expect(started)
        let other = try #require(GameUID(rawValue: "1300002186"))
        let signed = WatchStationSnapshot(syncedAt: now, proxyName: "Second", region: .asia, battery: nil,
                                          dailies: WatchSamples.dailies(signed: true, canClaim: false),
                                          weeklies: before.weeklies, timers: [], uid: other)
        let effects = state.finishClaim(.claimed(signed), requestID: requestID)
        #expect(effects == [.haptic(success: false)])
        #expect(state.snapshot == before)
        #expect(state.claim == .failed("Account changed. Sync with iPhone"))
    }

    @Test func switchingAccountsDiscardsThePreviousClaimReply() throws {
        let nextUID = try #require(GameUID(rawValue: "1300002186"))
        let first = WatchSamples.snapshot()
        var state = State(snapshot: first)
        let started = state.startClaim(for: WatchSamples.uid, at: now, requestID: requestID)
        #expect(started)
        let second = WatchStationSnapshot(syncedAt: now, proxyName: "Second", region: .asia,
                                          battery: nil, dailies: first.dailies, weeklies: first.weeklies,
                                          timers: [], uid: nextUID)
        _ = state.receive(second)
        #expect(state.claim == .ready)
        let nextRequest = UUID()
        let nextStarted = state.startClaim(for: nextUID, at: now, requestID: nextRequest)
        #expect(nextStarted)
        #expect(state.finishClaim(.accountMismatch, requestID: requestID).isEmpty)
        #expect(state.claim == .sending)
        #expect(state.finishClaim(nil, requestID: nextRequest) == [.haptic(success: false)])
        #expect(state.snapshot?.uid == nextUID)
    }

    @Test func aNewerSyncClearsTheLastOutcomeButNotAClaimInFlight() {
        var state = State(snapshot: WatchSamples.snapshot())
        _ = state.startClaim(for: WatchSamples.uid, at: now, requestID: requestID)
        _ = state.finishClaim(nil, requestID: requestID)

        _ = state.receive(WatchSamples.snapshot(syncedAt: WatchSamples.after(minutes: 2)))
        #expect(state.claim == .ready)

        _ = state.startClaim(for: WatchSamples.uid, at: now, requestID: requestID)
        _ = state.receive(WatchSamples.snapshot(syncedAt: WatchSamples.after(minutes: 3)))
        #expect(state.claim == .sending)
    }
}
