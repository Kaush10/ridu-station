import Foundation
import StationCore
import Synchronization
import Testing
@testable import StationPublicUI

struct StationInvariantTests {
    private func services(_ base: PublicServices, _ session: URLSession) -> PublicServices {
        PublicServices(storeFolder: base.storeFolder, vault: base.vault, session: session, now: base.now,
                       eventsFeed: base.eventsFeed, bannersAPI: base.bannersAPI, catalogURL: nil,
                       fallbackRegion: base.fallbackRegion, loadGate: base.loadGate, saveGate: base.saveGate,
                       remoteArt: false, notifier: base.notifier, loadNotify: base.loadNotify, saveNotify: base.saveNotify,
                       webPages: base.webPages, cloudKit: .noEntitlement)
    }

    /// The live read lands 1.5 s after launch, long before the foreground clock's next minute tick. The pass it reads
    /// shows at once, because the station's clock catches up to the read instead of hiding it as "from the future".
    @Test func aLiveReadShowsThePassBeforeTheNextMinuteTick() async throws {
        let scene = PublicFixtureScene.account
        let base = try PublicFixture.services(for: scene)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let launch = base.now()
        let clock = Mutex(launch)
        let note = Data(#"{"retcode":0,"data":{"energy":{"progress":{"current":120,"max":240},"restore":3600},"vitality":{"current":400,"max":400},"vhs_sale":{"sale_state":"SaleStateDoing"},"card_sign":"CardSignDone","member_card":{"is_open":true,"exp_time":864000,"member_card_state":"MemberCardStateACK"}}}"#.utf8)
        let session = PublicFixtureProtocol.session { req in
            guard req.url?.lastPathComponent == "note" else { return fixture(req) }
            clock.withLock { $0 = launch.addingTimeInterval(1.5) }
            return .data(note)
        }
        defer { session.invalidateAndCancel() }
        let station = PublicStation(services: PublicServices(
            storeFolder: base.storeFolder, vault: base.vault, session: session, now: { clock.withLock { $0 } },
            eventsFeed: base.eventsFeed, bannersAPI: base.bannersAPI, catalogURL: nil,
            fallbackRegion: base.fallbackRegion, loadGate: base.loadGate, saveGate: base.saveGate,
            remoteArt: false, notifier: base.notifier, loadNotify: base.loadNotify, saveNotify: base.saveNotify,
            webPages: base.webPages, cloudKit: .noEntitlement))
        #expect(station.inputs.now == launch)

        await station.start()

        let today = try #require(station.inputs.today)
        #expect(today.readAt == launch.addingTimeInterval(1.5))
        #expect(station.inputs.now == today.readAt)
        let pass = try #require(TodayPass(in: station.inputs))
        #expect(pass.daysLeft >= 9)
    }

    @Test func cappedRefreshKeepsTheMemberCardClaimAfterReopen() async throws {
        let scene = PublicFixtureScene.account
        let base = try PublicFixture.services(for: scene)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let uid = fixtureRole.uid
        let previousRead = base.now().addingTimeInterval(-720)
        let store = try StationPublicStore(folder: base.storeFolder)
        try await store.update { (a: inout PublicArchive) throws(PublicArchiveError) in
            let previous = TodaySnapshot(uid: uid, readAt: previousRead,
                battery: .init(current: 239, max: 240, fullAt: previousRead.addingTimeInterval(360), provenance: .live(readAt: previousRead)),
                engagement: .init(current: 400, max: 400), scratchCard: .scratched, videoStore: nil,
                interKnotPass: .inactive, riduWeekly: nil, lostVoidBounty: nil)
            try a.recordToday(previous)
        }
        let note = Data(#"{"retcode":0,"data":{"energy":{"progress":{"current":240,"max":240},"restore":0},"vitality":{"current":400,"max":400},"vhs_sale":{"sale_state":"SaleStateDoing"},"card_sign":"CardSignDone","member_card":{"is_open":true,"exp_time":86400,"member_card_state":"MemberCardStateACK"}}}"#.utf8)
        let session = PublicFixtureProtocol.session { req in
            req.url?.lastPathComponent == "note" ? .data(note) : fixture(req)
        }
        defer { session.invalidateAndCancel() }
        let station = PublicStation(services: services(base, session))
        await station.backgroundRefresh()
        let reopened = try StationPublicStore(folder: base.storeFolder)
        let today = try #require(await reopened.archive.today[uid])
        #expect(today.readAt == base.now())
        #expect(today.battery.current == 240)
        #expect(today.battery.fullAt == previousRead.addingTimeInterval(360))
        #expect(today.memberCard.claimedToday == true)
    }

    @Test(arguments: [false, true])
    func optionalRewardsHonorsTheGlobalGate(_ limit: Bool) async throws {
        let scene = PublicFixtureScene.account
        let base = try PublicFixture.services(for: scene)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let homes = Mutex(0)
        let session = PublicFixtureProtocol.session { req in
            if req.url?.lastPathComponent == "home" {
                homes.withLock { $0 += 1 }
                return limit ? .status(429) : .data(Data(#"{"retcode":-100}"#.utf8))
            }
            return fixture(req)
        }
        defer { session.invalidateAndCancel() }
        let station = PublicStation(services: services(base, session))
        await station.backgroundRefresh()
        #expect(homes.withLock { $0 } == 1)
        let expected: HoYoLABReadGate = limit ? .retryLater(.rateLimited, at: base.now().addingTimeInterval(900))
            : .paused(.sessionExpired(retcode: -100), since: base.now())
        #expect(station.inputs.gate == expected)
    }

    @Test func backgroundExpirationAllowsTheNextReadWhenNothingWasSaved() async throws {
        let scene = PublicFixtureScene.account
        let base = try PublicFixture.services(for: scene)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let notes = Mutex(0)
        let session = PublicFixtureProtocol.session { req in
            if req.url?.lastPathComponent == "note" {
                let count = notes.withLock { $0 += 1; return $0 }
                if count == 1 { return .hold }
            }
            return fixture(req)
        }
        defer { session.invalidateAndCancel() }
        let station = PublicStation(services: services(base, session))
        let coordinator = BackgroundRefreshCoordinator(scheduler: AuditScheduler(), nextRefreshDate: { nil }) {
            await station.backgroundRefresh()
        }
        let delivery = AuditDelivery()
        let work = coordinator.run(delivery)
        for _ in 0..<400 where notes.withLock({ $0 }) == 0 { try await Task.sleep(for: .milliseconds(5)) }
        try #require(notes.withLock { $0 } == 1)
        delivery.expire()
        await work.value
        #expect(delivery.completions == [false])
        #expect(station.inputs.gate == .open)
        #expect(station.inputs.today?.readAt != base.now())
        await station.backgroundRefresh()
        let count = notes.withLock { $0 }
        #expect(count == 2)
        #expect(station.inputs.today?.readAt == base.now())
    }

    @Test func aPauseDuringBackgroundDeliveryClearsTheNextRequest() async throws {
        let base = try PublicFixture.services(for: .account)
        let session = PublicFixtureProtocol.session { _ in .data(Data(#"{"retcode":-100}"#.utf8)) }
        defer { session.invalidateAndCancel() }
        let station = PublicStation(services: services(base, session))
        let scheduler = AuditScheduler()
        let coordinator = BackgroundRefreshCoordinator(scheduler: scheduler,
            nextRefreshDate: { await station.nextBackgroundRefresh }, refresh: { await station.backgroundRefresh() })
        let delivery = AuditDelivery()
        await coordinator.run(delivery).value
        #expect(await station.nextBackgroundRefresh == nil)
        #expect(delivery.completions == [true])
        #expect(scheduler.pending == nil)
    }

    @Test func aForegroundPauseClearsAnAlreadyScheduledRequest() async throws {
        let base = try PublicFixture.services(for: .account)
        let session = PublicFixtureProtocol.session { _ in .data(Data(#"{"retcode":-100}"#.utf8)) }
        defer { session.invalidateAndCancel() }
        let station = PublicStation(services: services(base, session))
        let scheduler = AuditScheduler()
        let coordinator = BackgroundRefreshCoordinator(scheduler: scheduler, station: station, refresh: {})
        await coordinator.scheduleNextRefresh()
        #expect(scheduler.pending == base.now().addingTimeInterval(1_800))

        await station.refresh()
        #expect(await station.nextBackgroundRefresh == nil)
        #expect(scheduler.pending == nil)
    }
}

private final class AuditScheduler: BackgroundRefreshScheduling {
    var pending: Date?
    func register(identifier: String, launch: @escaping @MainActor (any BackgroundRefreshTask) -> Void) -> Bool { true }
    func submit(identifier: String, earliest: Date) async throws { pending = earliest }
    func cancel(identifier: String) { pending = nil }
}

private nonisolated final class AuditDelivery: BackgroundRefreshTask {
    private let handler = Mutex<(@Sendable () -> Void)?>(nil)
    private let outcomes = Mutex<[Bool]>([])
    var completions: [Bool] { outcomes.withLock { $0 } }
    func setExpirationHandler(_ handler: @escaping @Sendable () -> Void) { self.handler.withLock { $0 = handler } }
    func setTaskCompleted(success: Bool) { outcomes.withLock { $0.append(success) } }
    func expire() { handler.withLock { $0 }?() }
}

private nonisolated final class HeldAuditNote: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var pending: HeldAuditNote?
    static var waiting: Bool { lock.withLock { pending != nil } }
    override class func canInit(with request: URLRequest) -> Bool { request.url?.lastPathComponent == "note" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    static func take() -> HeldAuditNote? { lock.withLock { defer { pending = nil }; return pending } }
    override func startLoading() { Self.lock.withLock { Self.pending = self } }
    override func stopLoading() {}
    func finish() {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        let note = Data(#"{"retcode":0,"data":{"energy":{"progress":{"current":100,"max":240},"restore":50400},"vitality":{"current":0,"max":400},"vhs_sale":{"sale_state":"SaleStateDoing"},"card_sign":"CardSignNo","member_card":{"is_open":false,"exp_time":0}}}"#.utf8)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: note)
        client?.urlProtocolDidFinishLoading(self)
    }
}

extension StationInvariantTests {
    @Test func anOlderReadPreservesANewerSessionExpiry() async throws {
        let scene = PublicFixtureScene.account
        let base = try PublicFixture.services(for: scene)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let routed = PublicFixtureProtocol.session { request in
            if request.url?.lastPathComponent == "sign" { return .data(Data(#"{"retcode":-100}"#.utf8)) }
            return fixture(request)
        }
        let config = routed.configuration
        config.protocolClasses = [HeldAuditNote.self, PublicFixtureProtocol.self]
        let session = URLSession(configuration: config)
        defer { routed.invalidateAndCancel(); session.invalidateAndCancel() }
        let station = PublicStation(services: services(base, session))
        let reading = Task { await station.backgroundRefresh() }
        defer { reading.cancel() }
        for _ in 0..<400 where !HeldAuditNote.waiting { try await Task.sleep(for: .milliseconds(5)) }
        let pending = HeldAuditNote.take()
        let held = try #require(pending)
        await station.signCheckIn()
        let paused = HoYoLABReadGate.paused(.sessionExpired(retcode: -100), since: base.now())
        try #require(station.inputs.gate == paused)
        held.finish()
        await reading.value
        #expect(station.inputs.gate == paused)
    }
}

extension StationInvariantTests {
    @Test(arguments: [true, false])
    func failedHistoryWaitsBeforeRepeating(_ limited: Bool) async throws {
        let scene = PublicFixtureScene.account
        let base = try PublicFixture.services(for: scene)
        let route = PublicFixture.accountRouter(scene.setup)
        let attempts = Mutex(0)
        let session = PublicFixtureProtocol.session { req in
            switch req.url?.lastPathComponent {
            case "month_info": return .data(Data(#"{"retcode":0,"data":{"data_month":"202611"}}"#.utf8))
            case "month_detail": return .data(Data(#"{"retcode":0,"data":{"data_month":"202611","list":[{"time":"2026-11-22T16:00:00Z","num":60,"action":"daily_activity_rewards"}]}}"#.utf8))
            case "award":
                attempts.withLock { $0 += 1 }
                return limited ? .status(429) : .data(Data(#"{"retcode":-100}"#.utf8))
            default: return route(req)
            }
        }
        defer { session.invalidateAndCancel() }
        let station = PublicStation(services: services(base, session))
        await station.start()
        // The archive starts without this day, so it only completes once the whole history read has ended.
        let day = try #require(GameDay("2026-11-22"))
        for _ in 0..<400 where station.inputs.archive.activity.state(of: fixtureRole.uid, on: day) != .dailiesComplete {
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(station.inputs.archive.activity.state(of: fixtureRole.uid, on: day) == .dailiesComplete)
        try #require(attempts.withLock { $0 } == 1)
        await station.refresh()
        let expected: HoYoLABReadGate = limited
            ? .retryLater(.rateLimited, at: base.now().addingTimeInterval(900))
            : .paused(.sessionExpired(retcode: -100), since: base.now())
        #expect(station.inputs.gate == expected)
        // History runs asynchronously after refresh returns. Give a wrong retry time to show.
        try await Task.sleep(for: .milliseconds(500))
        #expect(attempts.withLock { $0 } == 1)
    }
}

extension StationInvariantTests {
    @Test func foregroundRefreshSurvivesExpirationOfTheBackgroundOwner() async throws {
        let scene = PublicFixtureScene.account
        let base = try PublicFixture.services(for: scene)
        let fixture = PublicFixture.accountRouter(scene.setup)
        let notes = Mutex(0)
        let feedStarted = Mutex(false)
        let session = PublicFixtureProtocol.session { req in
            if req.url?.lastPathComponent == "note" {
                let number = notes.withLock { $0 += 1; return $0 }
                if number == 1 { return .hold }
            }
            if req.url == base.eventsFeed { feedStarted.withLock { $0 = true } }
            return fixture(req)
        }
        defer { session.invalidateAndCancel() }
        let station = PublicStation(services: services(base, session))
        let coordinator = BackgroundRefreshCoordinator(scheduler: AuditScheduler(), nextRefreshDate: { nil }) {
            await station.backgroundRefresh()
        }
        let delivery = AuditDelivery()
        let background = coordinator.run(delivery)
        defer { background.cancel() }
        for _ in 0..<400 where notes.withLock({ $0 }) == 0 { try await Task.sleep(for: .milliseconds(5)) }
        try #require(notes.withLock { $0 } == 1)
        let foreground = Task { await station.refresh(); return Task.isCancelled }
        defer { foreground.cancel() }
        for _ in 0..<400 where !feedStarted.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(5)) }
        try #require(feedStarted.withLock { $0 })
        delivery.expire()
        await background.value
        let foregroundWasCancelled = await foreground.value
        #expect(!foregroundWasCancelled)
        #expect(delivery.completions == [false])
        let afterOverlap = station.inputs.today?.readAt
        #expect(afterOverlap == base.now())
        await station.refresh()
        #expect(station.inputs.today?.readAt == base.now())
    }
}
