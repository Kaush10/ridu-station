import Foundation
import StationPublicUI
import Synchronization
import Testing
@testable import RiduStation

struct BackgroundRefreshCoordinatorTests {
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
                                                       refresh: {})

        await coordinator.scheduleNextRefresh()

        #expect(scheduler.requests.isEmpty)
        #expect(scheduler.cancellations == ["com.kaush.ridustation.refresh"])
    }

    @Test func expirationCompletesWithFailureBeforeTheCancelledWorkUnwinds() async {
        let (started, signalStarted) = AsyncStream<Void>.makeStream()
        var finishRefresh: CheckedContinuation<Void, Never>?
        var observedCancellation = false
        let next = Date(timeIntervalSince1970: 1_800)
        let scheduler = TestRefreshScheduler()
        let delivery = TestRefreshDelivery()
        let coordinator = BackgroundRefreshCoordinator(scheduler: scheduler, nextRefreshDate: { next }) {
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
                                                       nextRefreshDate: { nil }, refresh: {})

        await coordinator.run(delivery).value
        delivery.expire()

        #expect(delivery.completions == [true])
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
    private let expiration = Mutex<(@Sendable () -> Void)?>(nil)
    private let outcomes = Mutex<[Bool]>([])

    var completions: [Bool] { outcomes.withLock { $0 } }

    func setExpirationHandler(_ handler: @escaping @Sendable () -> Void) {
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
