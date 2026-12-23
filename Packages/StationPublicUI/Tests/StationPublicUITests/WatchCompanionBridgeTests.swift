import CoreGraphics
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
    @Test func finishesAndCurrentResultsTravelTogetherAndARefundRevokesTheFinish() async throws {
        let station = try await openScene(.today)
        var snapshot = WatchStationSnapshot.build(from: station.inputs)
        #if !RIDU_PAID_PASS
        #expect(snapshot.finishesUnlocked == false)
        #endif
        snapshot.finishesUnlocked = true
        snapshot.revision = 1
        let delivered = try WatchWire.snapshot(in: WatchWire.applicationContext(snapshot))
        #expect(delivered.results?.assault?.stars == 6)
        #expect(delivered.results?.shiyu?.rating == .s)
        #expect(delivered.finishesUnlocked == true)
        var state = WatchStationState(snapshot: delivered)
        snapshot.finishesUnlocked = false
        snapshot.revision = 2
        _ = state.receive(try WatchWire.snapshot(in: WatchWire.applicationContext(snapshot)))
        _ = state.receive(delivered)
        #expect(state.snapshot?.finishesUnlocked == false)
        #expect(state.snapshot?.results == delivered.results)
    }

    @Test func aClaimFromAnotherUIDDoesNotSignTheActiveProxy() async throws {
        let signs = Mutex(0)
        let (station, watch) = try watchStation(.todayCheckIn) { request in
            if request.url?.path().hasSuffix("/zzz/os/sign") == true { signs.withLock { $0 += 1 } }
            return nil
        }
        await station.start()
        watch.report()
        let uid = try #require(GameUID(rawValue: "1000000099"))

        #expect(try await watch.deliver(.claimDailyCheckIn(uid: uid)) == .accountMismatch)
        #expect(try await watch.deliver(["ridu.watch.command": "claimDailyCheckIn"])
            == .requiresPhone(reason: "Update Ridu Station on Watch"))
        #expect(signs.withLock { $0 } == 0)
        #expect(station.inputs.checkIn?.signedToday == false)
    }

    @Test func aSameTimestampChangeReachesTheWatchAndAnOldClaimReplyCannotUndoIt() async throws {
        let (station, watch) = try watchStation(.todayCheckIn)
        await station.start()
        watch.report()
        try await until { !watch.snapshots.isEmpty }
        let initial = try #require(watch.snapshots.last)
        var state = WatchStationState(snapshot: initial)
        let requestID = UUID()
        let started = state.startClaim(for: PublicFixture.role.uid, at: station.now(), requestID: requestID)
        try #require(started)
        let reply = try await watch.deliver(.claimDailyCheckIn(uid: PublicFixture.role.uid))
        let signed = try #require(reply.snapshot)
        #expect(signed == watch.snapshots.last)

        await station.setNotoriousHuntClears(2)
        try await until { watch.snapshots.last?.weeklies.notoriousHuntClears == 2 }
        let latest = try #require(watch.snapshots.last)
        let revisions = try [initial, signed, latest].map { try #require($0.revision) }
        #expect(revisions == [revisions[0], revisions[0] + 1, revisions[0] + 2])
        #expect(latest.syncedAt == initial.syncedAt)
        #expect(state.receive(latest) == [.persist(latest)])
        #expect(state.finishClaim(reply, requestID: requestID) == [.haptic(success: true)])
        #expect(state.snapshot?.weeklies.notoriousHuntClears == 2)
    }

    @Test func aClaimReplyKeepsItsRevisionAcrossRelaunchEvenWhenTheContextSendFailed() async throws {
        let (station, watch) = try watchStation(.todayCheckIn)
        await station.start()
        watch.report()
        let initial = try #require(watch.snapshots.last)
        watch.failure = URLError(.timedOut)

        let reply = try await watch.deliver(.claimDailyCheckIn(uid: PublicFixture.role.uid))
        let signed = try #require(reply.snapshot)
        let revision = try #require(signed.revision)
        #expect(revision > (try #require(initial.revision)))
        #expect(watch.snapshots.last == initial)

        let restarted = PublicStation(services: station.services)
        watch.failure = nil
        watch.report()
        #expect(watch.snapshots.last == signed)

        await restarted.start()
        await restarted.setNotoriousHuntClears(2)
        try await until { watch.snapshots.last?.weeklies.notoriousHuntClears == 2 }
        #expect(try #require(watch.snapshots.last?.revision) > revision)
    }

    @Test func theSnapshotCarriesTheStationsTodayWeekAndDeadlines() async throws {
        let station = try await openScene(.todayCheckIn)

        let snapshot = WatchStationSnapshot.build(from: station.inputs)

        #expect(snapshot.proxyName == "Proxy")
        #expect(snapshot.uid == PublicFixture.role.uid)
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
        #expect(snapshot.uid == nil)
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

    @Test func aSnapshotChangeReusesTheCheckedInArtUntilAPresetIsSaved() async throws {
        let (station, watch) = try watchStation(.todayCheckInSigned)
        let library = WidgetLibrary(folder: station.services.storeFolder)
        var preset = StationPreset(uid: PublicFixture.role.uid, name: "Daily")
        preset.art = .mindscape
        preset.frame = .bleed
        let context = try #require(CGContext(data: nil, width: 32, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        try library.save(preset, image: context.makeImage())
        await station.start()
        watch.report()
        try await until { watch.snapshots.last?.checkedInArt != nil }

        for file in try FileManager.default.contentsOfDirectory(at: library.folder, includingPropertiesForKeys: nil)
        where file.pathExtension == "jpg" {
            try FileManager.default.removeItem(at: file)
        }
        await station.setNotoriousHuntClears(2)
        try await until { watch.snapshots.last?.weeklies.notoriousHuntClears == 2 }
        #expect(watch.snapshots.last?.checkedInArt != nil)

        station.watchBridge.syncSelection()
        #expect(watch.snapshots.last?.checkedInArt == nil)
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
        let revision = try #require(watch.snapshots.last?.revision)
        station.inputs.now = station.inputs.now.addingTimeInterval(60)

        station.watchBridge.syncNow()

        #expect(watch.sent.count == count + 1)
        #expect(watch.snapshots.last?.syncedAt == station.inputs.now)
        #expect(watch.snapshots.last?.revision == revision)
    }

    @Test func aWatchClaimSignsInOnceAndSendsTheSignedDayBack() async throws {
        let (station, watch) = try watchStation(.todayCheckIn)
        await station.start()
        watch.report()

        let first = try await watch.deliver(.claimDailyCheckIn(uid: PublicFixture.role.uid))

        guard case .claimed(let snapshot) = first else {
            Issue.record("Expected claimed, got \(first)")
            return
        }
        #expect(snapshot.dailies?.checkInSignedToday == true)
        #expect(snapshot.dailies?.canClaimCheckIn == false)
        #expect(station.inputs.checkIn?.signedToday == true)
        #expect(watch.snapshots.last?.dailies?.checkInSignedToday == true)

        let second = try await watch.deliver(.claimDailyCheckIn(uid: PublicFixture.role.uid))
        guard case .alreadyClaimed(let again) = second else {
            Issue.record("Expected alreadyClaimed, got \(second)")
            return
        }
        #expect(again.dailies?.checkInSignedToday == true)
    }

    @Test func aClaimThatLaunchesTheAppInTheBackgroundNeedsNoForegroundStart() async throws {
        let (station, watch) = try watchStation(.todayCheckIn)
        watch.report()

        let result = try await watch.deliver(.claimDailyCheckIn(uid: PublicFixture.role.uid))

        #expect(result.snapshot?.dailies?.checkInSignedToday == true)
        #expect(station.inputs.checkIn?.signedToday == true)
    }

    @Test func aDaySignedElsewhereComesBackAsAlreadyClaimed() async throws {
        let (station, watch) = try watchStation(.todayCheckIn) { request in
            request.url?.path().hasSuffix("/zzz/os/sign") == true ? .data(Data(#"{"retcode":-5003}"#.utf8)) : nil
        }
        await station.start()

        let result = try await watch.deliver(.claimDailyCheckIn(uid: PublicFixture.role.uid))

        guard case .alreadyClaimed(let snapshot) = result else {
            Issue.record("Expected alreadyClaimed, got \(result)")
            return
        }
        #expect(snapshot.dailies?.checkInSignedToday == true)
    }

    @Test func acceptedCheckInUpdatesTheCardBeforeTheCalendarArrives() async throws {
        let signs = Mutex(0)
        let waiting = Mutex(false)
        let (station, _) = try watchStation(.todayCheckIn) { request in
            if request.url?.path().hasSuffix("/zzz/os/sign") == true {
                signs.withLock { $0 += 1 }
            }
            if request.url?.path().hasSuffix("/zzz/os/info") == true, signs.withLock({ $0 }) > 0 {
                waiting.withLock { $0 = true }
                return .hold
            }
            return nil
        }
        await station.start()
        let before = try #require(station.inputs.checkIn)
        let task = Task { await station.signCheckIn() }
        defer { task.cancel() }
        try await until { waiting.withLock { $0 } }
        let card = try #require(TodayAccountCards(in: station.inputs).checkIn)
        #expect(card.signedToday)
        #expect(card.total == before.totalDays + 1)
        #expect(card.today.reward == before.todaysReward)
        #expect(station.checkInAction == .idle)
        await station.signCheckIn()
        #expect(signs.withLock { $0 } == 1)
        task.cancel()
        await task.value
    }

    @Test func missingCalendarAfterSigningKeepsTheConfirmedRewardArt() async throws {
        let signed = Mutex(false)
        let (station, _) = try watchStation(.todayCheckIn) { request in
            if request.url?.path().hasSuffix("/zzz/os/sign") == true { signed.withLock { $0 = true } }
            if request.url?.path().hasSuffix("/zzz/os/home") == true, signed.withLock({ $0 }) {
                return .data(Data(#"{"retcode":-1,"message":"Unavailable","data":null}"#.utf8))
            }
            return nil
        }
        await station.start()
        let icon = try #require(station.inputs.checkIn?.todaysReward?.icon)
        await station.signCheckIn()
        #expect(station.inputs.checkIn?.signedToday == true)
        #expect(station.inputs.checkIn?.todaysReward?.icon == icon)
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

        let result = try await watch.deliver(.claimDailyCheckIn(uid: PublicFixture.role.uid))

        guard case .claimed(let snapshot) = result else {
            Issue.record("Expected claimed, got \(result)")
            return
        }
        #expect(snapshot.dailies?.checkInSignedToday == true)
        #expect(snapshot.dailies?.canClaimCheckIn == false)
        #expect(station.inputs.checkIn?.signedToday == true)
        #expect(station.checkInAction == .idle)
    }

    @Test(arguments: [
        (-100, "Sign in again on iPhone"), (1034, "Verify on iPhone"), (-110, "HoYoLAB isn't reachable"),
    ])
    func aRefusedClaimSendsTheWatchToThePhone(retcode: Int, reason: String) async throws {
        let (station, watch) = try watchStation(.todayCheckIn) { request in
            request.url?.path().hasSuffix("/zzz/os/sign") == true ? .data(Data("{\"retcode\":\(retcode)}".utf8)) : nil
        }
        await station.start()

        #expect(try await watch.deliver(.claimDailyCheckIn(uid: PublicFixture.role.uid)) == .requiresPhone(reason: reason))
        #expect(try await watch.deliver(.claimDailyCheckIn(uid: PublicFixture.role.uid)) == .requiresPhone(reason: reason))
    }

    @Test func anOfflineClaimAndASignedOutOneBothAskForThePhone() async throws {
        let (station, watch) = try watchStation(.todayCheckIn) { request in
            request.url?.path().hasSuffix("/zzz/os/sign") == true ? .failure(.notConnectedToInternet) : nil
        }
        await station.start()
        #expect(try await watch.deliver(.claimDailyCheckIn(uid: PublicFixture.role.uid)) == .requiresPhone(reason: "HoYoLAB isn't reachable"))

        await station.signOut()
        #expect(try await watch.deliver(.claimDailyCheckIn(uid: PublicFixture.role.uid)) == .requiresPhone(reason: "Sign in on iPhone"))
    }

    @Test func aLaunchBeforeTheEventsFeedKeepsTheEventRowsAlreadyOnTheWatch() async throws {
        let (station, watch) = try watchStation(.todayCheckIn)
        let running = WatchStationSnapshot.Deadline(kind: .event, title: "Still running",
                                                    closesAt: america(12, 20, 4, 0))
        watch.applicationContext = try WatchWire.applicationContext(
            .init(syncedAt: america(12, 3, 9, 0), proxyName: "Proxy", region: .america, battery: nil, dailies: nil,
                  weeklies: .init(riduWeekly: nil, lostVoidBounty: nil, notoriousHuntClears: nil, weeklyResetsAt: nil),
                  timers: [running], uid: fixtureRole.uid))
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
