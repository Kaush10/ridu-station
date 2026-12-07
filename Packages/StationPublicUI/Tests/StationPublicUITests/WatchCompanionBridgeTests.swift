import Foundation
import StationCore
import Synchronization
import Testing
@testable import StationPublicUI

final class FakeWatchTransport: WatchSessionTransport {
    var sent: [[String: Any]] = []
    var applicationContext: [String: Any] = [:]
    var failure: (any Error)?
    private(set) weak var handler: (any WatchSessionHandler)?

    var snapshots: [WatchStationSnapshot] { sent.compactMap { try? WatchWire.snapshot(in: $0) } }

    func activate(handler: any WatchSessionHandler) {
        self.handler = handler
    }

    func updateApplicationContext(_ context: [String: Any]) throws {
        if let failure { throw failure }
        applicationContext = context
        sent.append(context)
    }

    func report(_ status: WatchSessionStatus = .init(activationState: .activated, isPaired: true,
                                                     isWatchAppInstalled: true, isReachable: true)) {
        handler?.watchSessionChanged(status, error: nil)
    }

    /// The same two wire calls `WCSessionTransport` makes around the handler.
    func deliver(_ command: WatchCommand) async throws -> WatchCommandResult {
        try await deliver(WatchWire.message(command))
    }

    func deliver(_ message: [String: Any]) async throws -> WatchCommandResult {
        let received = try #require(WatchWire.command(in: message))
        let handler = try #require(handler)
        return try WatchWire.result(in: WatchWire.reply(await handler.watchSessionReceived(received)))
    }
}

struct WatchCompanionBridgeTests {
    @Test func aClaimFromAnotherUIDDoesNotSignTheActiveProxy() async throws {
        let (station, watch) = try watchStation(.todayCheckIn)
        await station.start()
        watch.report()

        let result = try await watch.deliver([
            "ridu.watch.command": "claimDailyCheckIn",
            "ridu.watch.uid": "1000000099",
        ])

        #expect(result.snapshot == nil)
        #expect(station.inputs.checkIn?.signedToday == false)
    }

    @Test func aSameTimestampChangeReachesTheWatchAndAnOldClaimReplyCannotUndoIt() async throws {
        let (station, watch) = try watchStation(.todayCheckIn)
        await station.start()
        watch.report()
        try await until { !watch.snapshots.isEmpty }
        let initial = try #require(watch.snapshots.last)
        var state = WatchStationState(snapshot: initial)
        _ = state.startClaim(at: station.now())
        let reply = try await watch.deliver(.claimDailyCheckIn)

        await station.setNotoriousHuntClears(2)
        try await until { watch.snapshots.last?.weeklies.notoriousHuntClears == 2 }
        let latest = try #require(watch.snapshots.last)
        #expect(latest.syncedAt == initial.syncedAt)
        #expect(state.receive(latest) == [.persist(latest)])
        #expect(state.finishClaim(reply) == [.haptic(success: true)])
        #expect(state.snapshot?.weeklies.notoriousHuntClears == 2)
    }

    @Test func theSnapshotCarriesTheStationsTodayWeekAndDeadlines() async throws {
        let station = try await openScene(.todayCheckIn)

        let snapshot = WatchStationSnapshot.build(from: station.inputs)

        #expect(snapshot.proxyName == "Proxy")
        #expect(snapshot.region == .america)
        #expect(snapshot.battery == .init(current: 182, max: 240, fullAt: america(12, 4, 15, 29),
                                          observedAt: america(12, 4, 9, 41)))
        #expect(snapshot.dailies?.checkInSignedToday == false)
        #expect(snapshot.dailies?.canClaimCheckIn == true)
        #expect(snapshot.dailies?.resetsAt == america(12, 5, 4, 0))
        #expect(snapshot.weeklies.weeklyResetsAt == america(12, 7, 4, 0))
        #expect(snapshot.weeklies.notoriousHuntMax == 3)
        #expect(snapshot.timers.count <= 5)
        #expect(snapshot.timers.map(\.closesAt) == snapshot.timers.map(\.closesAt).sorted())
        let assault = try #require(snapshot.timers.first { $0.title == "Deadly Assault" })
        #expect(assault.kind == .deadlyAssault(stars: 6, maxStars: 9))
        #expect(assault.closesAt == america(12, 5, 4, 0))
        #expect(snapshot.timers.contains { $0.title == "Shiyu Defense" })
        #expect(snapshot.timers.contains { $0.kind == .doubleDrop })
        #expect(try WatchWire.applicationContext(snapshot).values.compactMap { ($0 as? Data)?.count }.allSatisfy { $0 < 5120 })
    }

    @Test func aGuestSendsDeadlinesWithoutInventingProgress() async throws {
        let station = try await openScene(.todayColdStart)

        let snapshot = WatchStationSnapshot.build(from: station.inputs)

        #expect(snapshot.proxyName == nil)
        #expect(snapshot.battery == nil)
        #expect(snapshot.dailies == nil)
        #expect(snapshot.weeklies.notoriousHuntClears == nil)
        #expect(snapshot.timers.contains { $0.kind == .shiyuDefense(nil) })
    }

    @Test func nothingIsSentUntilTheWatchAppIsInstalledAndRepeatsAreDropped() async throws {
        let (station, watch) = try watchStation(.todayCheckIn)
        await station.start()
        watch.report(.init(activationState: .activated, isPaired: true))
        try await Task.sleep(for: .milliseconds(50))
        #expect(watch.sent.isEmpty)
        #expect(station.watchBridge.pairing.isPaired)
        #expect(!station.watchBridge.pairing.isWatchAppInstalled)

        watch.report()
        try await until { !watch.sent.isEmpty }
        #expect(watch.snapshots.last?.dailies?.checkInSignedToday == false)
        #expect(station.watchBridge.pairing.lastSyncedAt == station.now())
        try await Task.sleep(for: .milliseconds(50))
        let count = watch.sent.count

        station.inputs.now = station.inputs.now.addingTimeInterval(60)
        watch.report()
        try await Task.sleep(for: .milliseconds(50))
        #expect(watch.sent.count == count)

        await station.setNotoriousHuntClears(2)
        try await until { watch.sent.count > count }
        #expect(watch.snapshots.last?.weeklies.notoriousHuntClears == 2)
    }

    @Test func syncNowResendsUnchangedContentButOnlyToAnInstalledWatch() async throws {
        let (station, watch) = try watchStation(.todayCheckIn)
        await station.start()
        station.watchBridge.syncNow()
        #expect(watch.sent.isEmpty)

        watch.report()
        try await until { !watch.sent.isEmpty }
        try await Task.sleep(for: .milliseconds(50))
        let count = watch.sent.count
        station.inputs.now = station.inputs.now.addingTimeInterval(60)

        station.watchBridge.syncNow()

        #expect(watch.sent.count == count + 1)
        #expect(watch.snapshots.last?.syncedAt == station.inputs.now)
    }

    @Test func aWatchClaimSignsInOnceAndSendsTheSignedDayBack() async throws {
        let (station, watch) = try watchStation(.todayCheckIn)
        await station.start()
        watch.report()

        let first = try await watch.deliver(.claimDailyCheckIn)

        guard case .claimed(let snapshot) = first else {
            Issue.record("Expected claimed, got \(first)")
            return
        }
        #expect(snapshot.dailies?.checkInSignedToday == true)
        #expect(snapshot.dailies?.canClaimCheckIn == false)
        #expect(station.inputs.checkIn?.signedToday == true)
        #expect(watch.snapshots.last?.dailies?.checkInSignedToday == true)

        let second = try await watch.deliver(.claimDailyCheckIn)
        guard case .alreadyClaimed(let again) = second else {
            Issue.record("Expected alreadyClaimed, got \(second)")
            return
        }
        #expect(again.dailies?.checkInSignedToday == true)
    }

    @Test func aClaimThatLaunchesTheAppInTheBackgroundNeedsNoForegroundStart() async throws {
        let (station, watch) = try watchStation(.todayCheckIn)
        watch.report()

        let result = try await watch.deliver(.claimDailyCheckIn)

        #expect(result.snapshot?.dailies?.checkInSignedToday == true)
        #expect(station.inputs.checkIn?.signedToday == true)
    }

    @Test func aDaySignedElsewhereComesBackAsAlreadyClaimed() async throws {
        let (station, watch) = try watchStation(.todayCheckIn) { request in
            request.url?.path().hasSuffix("/zzz/os/sign") == true ? .data(Data(#"{"retcode":-5003}"#.utf8)) : nil
        }
        await station.start()

        let result = try await watch.deliver(.claimDailyCheckIn)

        guard case .alreadyClaimed(let snapshot) = result else {
            Issue.record("Expected alreadyClaimed, got \(result)")
            return
        }
        #expect(snapshot.dailies?.checkInSignedToday == true)
    }

    @Test func aSignInThatLandsStaysClaimedWhenTheReadAfterItFails() async throws {
        let signed = Mutex(false)
        let (station, watch) = try watchStation(.todayCheckIn) { request in
            if request.url?.path().hasSuffix("/zzz/os/sign") == true {
                signed.withLock { $0 = true }
                return nil
            }
            let rereads = request.url?.path().hasSuffix("/zzz/os/info") == true && signed.withLock { $0 }
            return rereads ? .failure(.notConnectedToInternet) : nil
        }
        await station.start()

        let result = try await watch.deliver(.claimDailyCheckIn)

        guard case .claimed(let snapshot) = result else {
            Issue.record("Expected claimed, got \(result)")
            return
        }
        #expect(snapshot.dailies?.checkInSignedToday == true)
        #expect(snapshot.dailies?.canClaimCheckIn == false)
    }

    @Test(arguments: [
        (-100, "Sign in again on iPhone"), (1034, "Verify on iPhone"), (-110, "HoYoLAB isn't reachable"),
    ])
    func aRefusedClaimSendsTheWatchToThePhone(retcode: Int, reason: String) async throws {
        let (station, watch) = try watchStation(.todayCheckIn) { request in
            request.url?.path().hasSuffix("/zzz/os/sign") == true ? .data(Data("{\"retcode\":\(retcode)}".utf8)) : nil
        }
        await station.start()

        #expect(try await watch.deliver(.claimDailyCheckIn) == .requiresPhone(reason: reason))
        #expect(try await watch.deliver(.claimDailyCheckIn) == .requiresPhone(reason: reason))
    }

    @Test func anOfflineClaimAndASignedOutOneBothAskForThePhone() async throws {
        let (station, watch) = try watchStation(.todayCheckIn) { request in
            request.url?.path().hasSuffix("/zzz/os/sign") == true ? .failure(.notConnectedToInternet) : nil
        }
        await station.start()
        #expect(try await watch.deliver(.claimDailyCheckIn) == .requiresPhone(reason: "HoYoLAB isn't reachable"))

        station.signOut()
        #expect(try await watch.deliver(.claimDailyCheckIn) == .requiresPhone(reason: "Sign in on iPhone"))
    }

    @Test func aLaunchBeforeTheEventsFeedKeepsTheEventRowsAlreadyOnTheWatch() async throws {
        let (station, watch) = try watchStation(.todayCheckIn)
        let running = WatchStationSnapshot.Deadline(kind: .event, title: "Still running",
                                                    closesAt: america(12, 20, 4, 0))
        watch.applicationContext = try WatchWire.applicationContext(
            .init(syncedAt: america(12, 3, 9, 0), proxyName: "Proxy", region: .america, battery: nil, dailies: nil,
                  weeklies: .init(riduWeekly: nil, lostVoidBounty: nil, notoriousHuntClears: nil, weeklyResetsAt: nil),
                  timers: [running]))
        watch.report()

        try await until { !watch.sent.isEmpty }

        #expect(station.inputs.events == nil)
        #expect(watch.snapshots.last?.timers.contains(running) == true)
        #expect(watch.snapshots.last?.proxyName == "Proxy")
    }

    @Test func aFailedSendIsReportedAndRetried() async throws {
        let (station, watch) = try watchStation(.todayCheckIn)
        watch.failure = URLError(.timedOut)
        watch.report()
        await station.start()
        try await until { station.watchBridge.pairing.lastError != nil }
        #expect(station.watchBridge.pairing.lastSyncedAt == nil)

        watch.failure = nil
        watch.report()

        try await until { !watch.sent.isEmpty }
        #expect(station.watchBridge.pairing.lastError == nil)
        #expect(station.watchBridge.pairing.lastSyncedAt != nil)
    }

    @Test func aPhoneWithoutWatchSupportSaysSo() async throws {
        let station = try await openScene(.todayCheckIn)

        #expect(!station.watchBridge.pairing.isSupported)
        #expect(station.watchBridge.pairing.activationState == .notActivated)
    }

    private func watchStation(_ scene: PublicFixtureScene,
                              override: (@Sendable (URLRequest) -> FixtureReply?)? = nil) throws
        -> (PublicStation, FakeWatchTransport) {
        let base = try PublicFixture.services(for: scene)
        let route = PublicFixture.accountRouter(scene.setup)
        let session = override.map { override in
            PublicFixtureProtocol.session { override($0) ?? route($0) }
        } ?? base.session
        let watch = FakeWatchTransport()
        let services = PublicServices(storeFolder: base.storeFolder, vault: base.vault, session: session, now: base.now,
                                      eventsFeed: base.eventsFeed, bannersAPI: base.bannersAPI, catalogURL: nil,
                                      fallbackRegion: base.fallbackRegion, loadGate: base.loadGate,
                                      saveGate: base.saveGate, remoteArt: false, notifier: base.notifier,
                                      loadNotify: base.loadNotify, saveNotify: base.saveNotify,
                                      webPages: base.webPages, cloudKit: .noEntitlement,
                                      watchTransport: { watch })
        return (PublicStation(services: services), watch)
    }

    private func until(_ predicate: () -> Bool) async throws {
        for _ in 0..<400 {
            if predicate() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(predicate())
    }
}
