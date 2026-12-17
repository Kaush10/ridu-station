import Foundation
import StationCore
@testable import StationPublicUI
import Synchronization
import Testing
@testable import RiduStation

struct BackgroundRefreshCoordinatorTests {
    private static func nominalEnvironment(now: Date) -> BackgroundRefreshEnvironment {
        BackgroundRefreshEnvironment(
            now: { now },
            isLowPowerModeEnabled: { false },
            thermalState: { .nominal }
        )
    }

    @Test func registersThePermittedIdentifierOnlyOnce() throws {
        let scheduler = TestRefreshScheduler()
        let coordinator = BackgroundRefreshCoordinator(scheduler: scheduler, nextRefreshDate: { nil }, refresh: {})
        let permitted = try #require(Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String])

        coordinator.register()
        coordinator.register()

        #expect(scheduler.registrations == ["com.kaush.ridustation.refresh"])
        #expect(scheduler.registrations == permitted)
    }

    @Test func schedulesTheLinkedAccountThirtyMinutesFromTheStationClock() async throws {
        let scene = PublicFixtureScene.account
        let station = PublicStation(services: try PublicFixture.services(for: scene))
        let scheduler = TestRefreshScheduler()
        let coordinator = BackgroundRefreshCoordinator(scheduler: scheduler,
                                                       nextRefreshDate: { await station.nextBackgroundRefresh },
                                                       environment: Self.nominalEnvironment(now: scene.now),
                                                       refresh: {})

        await coordinator.scheduleNextRefresh()

        #expect(scheduler.requests == [scene.now.addingTimeInterval(1_800)])
        #expect(scheduler.cancellations.isEmpty)
    }

    @Test func cancelsTheRequestWhenTheAccountReadGateIsPaused() async throws {
        let station = PublicStation(services: try PublicFixture.services(for: .accountVerify))
        let scheduler = TestRefreshScheduler()
        let coordinator = BackgroundRefreshCoordinator(scheduler: scheduler,
                                                       nextRefreshDate: { await station.nextBackgroundRefresh },
                                                       environment: Self.nominalEnvironment(now: PublicFixtureScene.accountVerify.now),
                                                       refresh: {})

        await coordinator.scheduleNextRefresh()

        #expect(scheduler.requests.isEmpty)
        #expect(scheduler.cancellations == ["com.kaush.ridustation.refresh"])
    }

    @Test func expirationCompletesWithFailureBeforeTheCancelledWorkUnwinds() async {
        let (started, signalStarted) = AsyncStream<Void>.makeStream()
        var finishRefresh: CheckedContinuation<Void, Never>?
        var observedCancellation = false
        let now = Date(timeIntervalSince1970: 0)
        let next = Date(timeIntervalSince1970: 1_800)
        let scheduler = TestRefreshScheduler()
        let delivery = TestRefreshDelivery()
        let coordinator = BackgroundRefreshCoordinator(scheduler: scheduler, nextRefreshDate: { next },
                                                       environment: Self.nominalEnvironment(now: now)) {
            await withCheckedContinuation { continuation in
                finishRefresh = continuation
                signalStarted.yield(())
            }
            observedCancellation = Task.isCancelled
        }
        let work = coordinator.run(delivery)
        var start = started.makeAsyncIterator()
        await start.next()

        await Task.detached { delivery.expire() }.value
        #expect(delivery.completions == [false])

        finishRefresh?.resume()
        await work.value
        #expect(observedCancellation)
        #expect(delivery.completions == [false])
        #expect(scheduler.requests == [next])
    }

    @Test func aDeliveredRefreshCompletesOnceOnSuccess() async {
        let delivery = TestRefreshDelivery()
        let coordinator = BackgroundRefreshCoordinator(scheduler: TestRefreshScheduler(),
                                                       nextRefreshDate: { nil },
                                                       environment: Self.nominalEnvironment(now: Date(timeIntervalSince1970: 0)),
                                                       refresh: {})

        await coordinator.run(delivery).value
        delivery.expire()

        #expect(delivery.completions == [true])
    }

    @Test func throwingRefreshCompletesExactlyOnceWithFailure() async {
        enum SampleError: Error { case networkDown }

        let delivery = TestRefreshDelivery()
        let scheduler = TestRefreshScheduler()
        let now = Date(timeIntervalSince1970: 1_000)
        let coordinator = BackgroundRefreshCoordinator(scheduler: scheduler,
                                                       nextRefreshDate: { now.addingTimeInterval(1_800) },
                                                       environment: Self.nominalEnvironment(now: now)) {
            throw SampleError.networkDown
        }

        await coordinator.run(delivery).value
        delivery.expire()
        delivery.expire()

        #expect(delivery.completions == [false])
        #expect(scheduler.requests == [now.addingTimeInterval(1_800)])
    }

    @Test func immediateExpirationBeforeTaskAttachmentStillCancelsAndCompletesOnce() async {
        var ranRefresh = false
        let delivery = TestRefreshDelivery(expireImmediatelyOnRegister: true)
        let coordinator = BackgroundRefreshCoordinator(scheduler: TestRefreshScheduler(),
                                                       nextRefreshDate: { nil },
                                                       environment: Self.nominalEnvironment(now: Date(timeIntervalSince1970: 0))) {
            ranRefresh = true
        }

        await coordinator.run(delivery).value

        #expect(!ranRefresh)
        #expect(delivery.completions == [false])
    }

    @Test func lowPowerModeSkipsRefreshAndReschedulesWithDeferredFloor() async {
        let now = Date(timeIntervalSince1970: 10_000)
        let requested = now.addingTimeInterval(1_800)
        var ranRefresh = false
        let scheduler = TestRefreshScheduler()
        let delivery = TestRefreshDelivery()
        let environment = BackgroundRefreshEnvironment(
            now: { now },
            isLowPowerModeEnabled: { true },
            thermalState: { .nominal }
        )
        let coordinator = BackgroundRefreshCoordinator(scheduler: scheduler,
                                                       nextRefreshDate: { requested },
                                                       environment: environment) {
            ranRefresh = true
        }

        await coordinator.run(delivery).value

        #expect(!ranRefresh)
        #expect(delivery.completions == [true])
        #expect(scheduler.requests == [now.addingTimeInterval(BackgroundRefreshCoordinator.deferredRefreshInterval)])
    }

    @Test func criticalThermalStateSkipsRefreshAndReschedulesWithDeferredFloor() async {
        let now = Date(timeIntervalSince1970: 20_000)
        let requested = now.addingTimeInterval(1_800)
        var ranRefresh = false
        let scheduler = TestRefreshScheduler()
        let delivery = TestRefreshDelivery()
        let environment = BackgroundRefreshEnvironment(
            now: { now },
            isLowPowerModeEnabled: { false },
            thermalState: { .critical }
        )
        let coordinator = BackgroundRefreshCoordinator(scheduler: scheduler,
                                                       nextRefreshDate: { requested },
                                                       environment: environment) {
            ranRefresh = true
        }

        await coordinator.run(delivery).value

        #expect(!ranRefresh)
        #expect(delivery.completions == [true])
        #expect(scheduler.requests == [now.addingTimeInterval(BackgroundRefreshCoordinator.deferredRefreshInterval)])
    }

    @Test func minimumIntervalBoundsScheduleRequestsToProtectBackgroundBudget() async {
        let now = Date(timeIntervalSince1970: 50_000)
        let tooSoon = now.addingTimeInterval(60)
        let scheduler = TestRefreshScheduler()
        let coordinator = BackgroundRefreshCoordinator(scheduler: scheduler,
                                                       nextRefreshDate: { tooSoon },
                                                       environment: Self.nominalEnvironment(now: now),
                                                       refresh: {})

        await coordinator.scheduleNextRefresh()

        let expectedFloor = now.addingTimeInterval(BackgroundRefreshCoordinator.minimumRefreshInterval)
        #expect(scheduler.requests == [expectedFloor])
        #expect(SystemBackgroundRefreshScheduler.clampedEarliestDate(tooSoon, now: now) == expectedFloor)
        #expect(SystemBackgroundRefreshScheduler.clampedEarliestDate(now.addingTimeInterval(3_600), now: now)
            == now.addingTimeInterval(3_600))
    }

    @Test func watchPayloadAbove65KBTrimsDeterministicallyBelowBudget() throws {
        var oversized = try Self.richWatchSnapshot(revision: 1)
        oversized.checkedInArt = Data(repeating: 0xAB, count: 70 * 1024)

        let prepared = try #require(WatchCompanionBridge.preparedApplicationContext(for: oversized))

        #expect(prepared.serializedBytes <= WatchCompanionBridge.maxApplicationContextBytes)
        #expect(prepared.serializedBytes < 65 * 1024)
        #expect(prepared.snapshot.checkedInArt == nil)
        #expect(prepared.snapshot.battery == oversized.battery)
        #expect(prepared.snapshot.dailies == oversized.dailies)
        #expect(try WatchWire.snapshot(in: prepared.context) == prepared.snapshot)
    }

    @Test func watchPayloadTrimmingProgressivelyDropsSecondaryFieldsUnderTightBudget() throws {
        let full = try Self.richWatchSnapshot(revision: 2)
        let baseline = try #require(WatchCompanionBridge.preparedApplicationContext(for: full))
        let tighterBudget = baseline.serializedBytes - 120

        let trimmed = try #require(WatchCompanionBridge.preparedApplicationContext(for: full, maxBytes: tighterBudget))

        #expect(trimmed.serializedBytes <= tighterBudget)
        #expect(trimmed.snapshot.battery == full.battery)
        #expect(trimmed.snapshot.uid == full.uid)
        #expect(trimmed.snapshot.results == nil || trimmed.snapshot.timers.count < full.timers.count)
        #expect(try WatchWire.snapshot(in: trimmed.context) == trimmed.snapshot)
    }

    @Test func watchBridgeDeduplicatesIdenticalPushesAndHandlesUnreadySessionsCleanly() throws {
        let transport = TestWatchTransport()
        let bridge = WatchCompanionBridge(transport: transport)
        let first = try Self.richWatchSnapshot(revision: 1)

        // Unpaired, uninstalled, and inactive states never send and never record errors.
        bridge.watchSessionChanged(.init(activationState: .activated, isPaired: false, isWatchAppInstalled: false), error: "unpaired")
        #expect(!bridge.push(first))
        #expect(transport.sent.isEmpty)
        #expect(bridge.pairing.lastError == nil)

        bridge.watchSessionChanged(.init(activationState: .activated, isPaired: true, isWatchAppInstalled: false), error: "not installed")
        #expect(!bridge.push(first))
        #expect(transport.sent.isEmpty)
        #expect(bridge.pairing.lastError == nil)

        bridge.watchSessionChanged(.init(activationState: .inactive, isPaired: true, isWatchAppInstalled: true), error: "inactive")
        #expect(!bridge.push(first))
        #expect(transport.sent.isEmpty)
        #expect(bridge.pairing.lastError == nil)

        // Activated + paired + installed sends once, then deduplicates identical content.
        bridge.watchSessionChanged(.init(activationState: .activated, isPaired: true, isWatchAppInstalled: true, isReachable: true), error: nil)
        #expect(bridge.push(first))
        #expect(transport.sent.count == 1)

        var sameContentLater = first
        sameContentLater.syncedAt = first.syncedAt.addingTimeInterval(60)
        sameContentLater.revision = 2
        #expect(!bridge.push(sameContentLater))
        #expect(transport.sent.count == 1)

        // Temporary inactive bounce still deduplicates against the last sent snapshot.
        bridge.watchSessionChanged(.init(activationState: .inactive, isPaired: true, isWatchAppInstalled: true), error: nil)
        bridge.watchSessionChanged(.init(activationState: .activated, isPaired: true, isWatchAppInstalled: true), error: nil)
        #expect(!bridge.push(first))
        #expect(transport.sent.count == 1)

        // Forced push and genuinely changed content both transmit.
        #expect(bridge.push(sameContentLater, force: true))
        #expect(transport.sent.count == 2)

        var updated = try Self.richWatchSnapshot(revision: 3, batteryCurrent: 210)
        updated.syncedAt = first.syncedAt.addingTimeInterval(120)
        #expect(bridge.push(updated))
        #expect(transport.sent.count == 3)
    }

    @Test func metricKitCollectorRedactsUserIdentifiableStrings() {
        let sensitive = """
        Crash at /Users/player/dev/ridu-station/App.swift for user@example.com \
        container /var/mobile/Containers/Data/Application/123E4567-E89B-12D3-A456-426614174000/Documents \
        uid 1000000042 ip 192.168.1.44 url https://sg-public-api.hoyolab.com/event?authkey=secret123 \
        ltoken_v2=v2_supersecretvalue Bearer eyJhbGciOiJIUzI1NiJ9.payload
        """

        let redacted = StationMetricKitCollector.redact(sensitive, maxLength: 500)

        #expect(!redacted.contains("player"))
        #expect(!redacted.contains("user@example.com"))
        #expect(!redacted.contains("123E4567-E89B-12D3-A456-426614174000"))
        #expect(!redacted.contains("1000000042"))
        #expect(!redacted.contains("192.168.1.44"))
        #expect(!redacted.contains("secret123"))
        #expect(!redacted.contains("v2_supersecretvalue"))
        #expect(!redacted.contains("eyJhbGciOiJIUzI1NiJ9"))
        #expect(StationMetricKitCollector.redact(String(repeating: "a", count: 300)).count
            <= StationMetricKitCollector.maxRedactedStringLength)
    }

    @Test func metricKitCollectorBoundsSummariesCapturesOOMAndExcludesFromBackup() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "metrickit-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let summaryFile = folder.appending(path: "telemetry-summary-v1.json")
        let collector = StationMetricKitCollector(diagnosticStore: .local, summaryFile: summaryFile, subscribe: false)

        var batch: [StationMetricKitCollector.TelemetrySummary] = []
        for index in 1...24 {
            let kind: StationMetricKitCollector.TelemetrySummary.Kind = index.isMultiple(of: 2) ? .diagnostics : .metrics
            batch.append(StationMetricKitCollector.TelemetrySummary(
                kind: kind,
                appVersion: "1.0.0",
                crashCount: index.isMultiple(of: 3) ? 1 : 0,
                hangCount: 1,
                longestHangSeconds: Double(index) * 0.5,
                oomCount: index == 24 ? 2 : 0,
                cpuExceptionCount: 0,
                longestCPUExceptionSeconds: nil,
                peakMemoryMB: 148.5,
                cpuSeconds: Double(index),
                scrollHitchTimeRatio: 0.02,
                terminationReason: "Jetsam kill for uid 1000000042 user@example.com"
            ))
        }

        await collector.record(summaries: batch)
        let stored = await collector.loadSummaries()

        #expect(stored.count == StationMetricKitCollector.maxStoredSummaries)
        #expect(stored.first?.cpuSeconds == 9)
        #expect(stored.last?.oomCount == 2)
        #expect(stored.last?.terminationReason?.contains("1000000042") == false)
        #expect(stored.last?.terminationReason?.contains("user@example.com") == false)

        let values = try summaryFile.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
    }

    @Test func launchCacheUsesProtectedAtomicWritesAndExcludesFromBackup() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "launch-cache-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = PublicLaunchCache(folder: folder)
        let account = try #require(HoYoLABAccountID(rawValue: "123456"))
        let day = try #require(GameDay(year: 2026, month: 12, day: 17))
        let checkIn = CheckIn(signedToday: true, totalDays: 12, rewards: [CheckIn.Reward(name: "Polychrome", count: 20)])

        cache.keep(checkIn, for: account, on: day)

        #expect(cache.checkIn(for: account, on: day) == checkIn)
        let folderValues = try folder.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(folderValues.isExcludedFromBackup == true)

        let checkInFile = folder.appending(path: "check-in.json")
        let fileValues = try checkInFile.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(fileValues.isExcludedFromBackup == true)

        #expect(PublicLaunchCache.writeOptions.contains(.atomic))
        #expect(PublicLaunchCache.writeOptions.contains(.completeFileProtectionUntilFirstUserAuthentication))
        let attributes = try FileManager.default.attributesOfItem(atPath: checkInFile.path)
        if let protection = attributes[.protectionKey] as? FileProtectionType {
            #expect(protection == .completeUntilFirstUserAuthentication)
        }
    }

    private static func richWatchSnapshot(revision: UInt64, batteryCurrent: Int = 182) throws -> WatchStationSnapshot {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let uid = try #require(GameUID(rawValue: "1000000042"))
        let weekly = TodaySnapshot.Weekly(meter: .init(current: 1_300, max: 1_300), resetsAt: now.addingTimeInterval(86_400))
        let snapshot = WatchStationSnapshot(
            syncedAt: now,
            proxyName: "Proxy Name For Watch Payload Guard",
            region: .america,
            battery: .init(current: batteryCurrent, max: 240, fullAt: now.addingTimeInterval(18_000), observedAt: now),
            dailies: .init(engagementCurrent: 400, engagementMax: 400, scratchCard: .scratched,
                           videoStore: .running, checkInSignedToday: true, canClaimCheckIn: false,
                           interKnotDaysLeft: 21, interKnotClaimedToday: true,
                           resetsAt: now.addingTimeInterval(43_200)),
            weeklies: .init(riduWeekly: weekly, lostVoidBounty: weekly, notoriousHuntClears: 3,
                            weeklyResetsAt: now.addingTimeInterval(259_200)),
            timers: [
                .init(kind: .shiyuDefense(.cleared(rating: .s, frontier: 7, score: 120_000)),
                      title: "Shiyu Defense", closesAt: now.addingTimeInterval(72_000)),
                .init(kind: .deadlyAssault(stars: 9, maxStars: 9),
                      title: "Deadly Assault", closesAt: now.addingTimeInterval(144_000)),
                .init(kind: .doubleDrop, title: "Advanced Bounty: Routine Cleanup", closesAt: now.addingTimeInterval(180_000)),
                .init(kind: .event, title: "Hollow Zero Special Operation Event", closesAt: now.addingTimeInterval(216_000)),
                .init(kind: .event, title: "New Eridu Broadcast Bonus Event", closesAt: now.addingTimeInterval(252_000)),
            ],
            uid: uid,
            revision: revision
        )
        return snapshot
    }
}

private final class TestRefreshScheduler: BackgroundRefreshScheduling {
    private(set) var registrations: [String] = []
    private(set) var requests: [Date] = []
    private(set) var cancellations: [String] = []

    func register(identifier: String, launch: @escaping @MainActor (any BackgroundRefreshTask) -> Void) -> Bool {
        registrations.append(identifier)
        return true
    }

    func submit(identifier: String, earliest: Date) async throws {
        requests.append(earliest)
    }

    func cancel(identifier: String) {
        cancellations.append(identifier)
    }
}

private nonisolated final class TestRefreshDelivery: BackgroundRefreshTask {
    private let expireImmediatelyOnRegister: Bool
    private let expiration = Mutex<(@Sendable () -> Void)?>(nil)
    private let outcomes = Mutex<[Bool]>([])

    init(expireImmediatelyOnRegister: Bool = false) {
        self.expireImmediatelyOnRegister = expireImmediatelyOnRegister
    }

    var completions: [Bool] { outcomes.withLock { $0 } }

    func setExpirationHandler(_ handler: @escaping @Sendable () -> Void) {
        if expireImmediatelyOnRegister {
            handler()
            return
        }
        expiration.withLock { $0 = handler }
    }

    func setTaskCompleted(success: Bool) {
        outcomes.withLock { $0.append(success) }
    }

    func expire() {
        let handler = expiration.withLock { expiration in
            defer { expiration = nil }
            return expiration
        }
        handler?()
    }
}

private final class TestWatchTransport: WatchSessionTransport {
    var applicationContext: [String: Any] = [:]
    var sent: [[String: Any]] = []

    func activate(handler: any WatchSessionHandler) {}

    func updateApplicationContext(_ context: [String: Any]) throws {
        applicationContext = context
        sent.append(context)
    }
}
