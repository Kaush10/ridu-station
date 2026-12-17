import Foundation
import StationCore
import Synchronization

@MainActor
public protocol BackgroundRefreshScheduling {
    func register(identifier: String, launch: @escaping @MainActor (any BackgroundRefreshTask) -> Void) -> Bool
    func submit(identifier: String, earliest: Date) async throws
    func cancel(identifier: String)
}

nonisolated public protocol BackgroundRefreshTask: Sendable {
    func setExpirationHandler(_ handler: @escaping @Sendable () -> Void)
    func setTaskCompleted(success: Bool)
}

nonisolated public struct BackgroundRefreshEnvironment: Sendable {
    public var now: @Sendable () -> Date
    public var isLowPowerModeEnabled: @Sendable () -> Bool
    public var thermalState: @Sendable () -> ProcessInfo.ThermalState

    public init(
        now: @escaping @Sendable () -> Date = Date.init,
        isLowPowerModeEnabled: @escaping @Sendable () -> Bool = { ProcessInfo.processInfo.isLowPowerModeEnabled },
        thermalState: @escaping @Sendable () -> ProcessInfo.ThermalState = { ProcessInfo.processInfo.thermalState }
    ) {
        self.now = now
        self.isLowPowerModeEnabled = isLowPowerModeEnabled
        self.thermalState = thermalState
    }

    public static let live = BackgroundRefreshEnvironment()

    public var shouldDefer: Bool {
        isLowPowerModeEnabled() || thermalState() == .critical
    }
}

@MainActor
public final class BackgroundRefreshCoordinator {
    /// Minimum interval enforced between scheduled refreshes so iOS does not throttle our background budget.
    nonisolated public static let minimumRefreshInterval: TimeInterval = 15 * 60
    /// Minimum interval used when deferring work under Low Power Mode or critical thermal pressure.
    nonisolated public static let deferredRefreshInterval: TimeInterval = 60 * 60

    private static let identifier = "com.kaush.ridustation.refresh"
    private let scheduler: any BackgroundRefreshScheduling
    private let nextRefreshDate: @MainActor () async -> Date?
    private let environment: BackgroundRefreshEnvironment
    private let refresh: @MainActor () async throws -> Void
    private var attemptedRegistration = false

    private struct TaskLifecycleState: Sendable {
        var completed = false
        var expired = false
        var work: Task<Void, Never>?
    }

    public init(scheduler: any BackgroundRefreshScheduling,
                nextRefreshDate: @escaping @MainActor () async -> Date?,
                environment: BackgroundRefreshEnvironment = .live,
                refresh: @escaping @MainActor () async throws -> Void) {
        self.scheduler = scheduler
        self.nextRefreshDate = nextRefreshDate
        self.environment = environment
        self.refresh = refresh
    }

    public convenience init(scheduler: any BackgroundRefreshScheduling, station: PublicStation,
                            environment: BackgroundRefreshEnvironment? = nil,
                            refresh: @escaping @MainActor () async throws -> Void) {
        let resolved = environment ?? BackgroundRefreshEnvironment(now: station.services.now)
        self.init(scheduler: scheduler, nextRefreshDate: { await station.nextBackgroundRefresh },
                  environment: resolved, refresh: refresh)
        station.cancelPendingBackgroundRefresh = { [weak self] in self?.cancelPendingRefresh() }
    }

    public func register() {
        guard !attemptedRegistration else { return }
        attemptedRegistration = true
        let registered = scheduler.register(identifier: Self.identifier) { [weak self] delivery in
            guard let self else {
                delivery.setTaskCompleted(success: false)
                return
            }
            run(delivery)
        }
        if registered {
            StationLog.record(.refresh(.registered))
        } else {
            StationLog.record(.refresh(.registrationFailed))
        }
    }

    public func scheduleNextRefresh() async {
        let earliest = await nextRefreshDate()
        guard !Task.isCancelled else { return }
        guard let earliest else {
            cancelPendingRefresh()
            return
        }
        let bounded = boundedEarliestDate(for: earliest)
        do {
            try await scheduler.submit(identifier: Self.identifier, earliest: bounded)
            StationLog.record(.refresh(.scheduled))
            if await nextRefreshDate() == nil { cancelPendingRefresh() }
        } catch {
            StationLog.record(.refresh(.schedulingFailed))
        }
    }

    private func boundedEarliestDate(for requested: Date) -> Date {
        let interval = environment.shouldDefer ? Self.deferredRefreshInterval : Self.minimumRefreshInterval
        let floor = environment.now().addingTimeInterval(interval)
        return max(requested, floor)
    }

    private func cancelPendingRefresh() {
        scheduler.cancel(identifier: Self.identifier)
        StationLog.record(.refresh(.pendingCleared))
    }

    @discardableResult
    public func run(_ delivery: any BackgroundRefreshTask) -> Task<Void, Never> {
        StationLog.record(.refresh(.started))
        let state = Mutex(TaskLifecycleState())

        func completeOnce(success: Bool, event: StationLog.Refresh) {
            let shouldComplete = state.withLock { state -> Bool in
                state.work = nil
                guard !state.completed else { return false }
                state.completed = true
                return true
            }
            guard shouldComplete else { return }
            delivery.setTaskCompleted(success: success)
            StationLog.record(.refresh(event))
        }

        delivery.setExpirationHandler {
            let (shouldComplete, workToCancel) = state.withLock { state -> (Bool, Task<Void, Never>?) in
                state.expired = true
                let work = state.work
                state.work = nil
                guard !state.completed else { return (false, work) }
                state.completed = true
                return (true, work)
            }
            workToCancel?.cancel()
            if shouldComplete {
                delivery.setTaskCompleted(success: false)
                StationLog.record(.refresh(.expired))
            }
        }

        let work = Task {
            await scheduleNextRefresh()
            if Task.isCancelled {
                completeOnce(success: false, event: .cancelled)
                return
            }
            if environment.shouldDefer {
                // Deferring under Low Power Mode or critical thermal pressure reschedules further out
                // and completes cleanly so iOS does not immediately retry and penalize our background budget.
                completeOnce(success: true, event: .readsDeferred)
                return
            }
            do {
                try await refresh()
                if await nextRefreshDate() == nil { cancelPendingRefresh() }
                let cancelled = Task.isCancelled
                completeOnce(success: !cancelled, event: cancelled ? .cancelled : .completed)
            } catch {
                if await nextRefreshDate() == nil { cancelPendingRefresh() }
                completeOnce(success: false, event: .cancelled)
            }
        }

        let alreadyExpired = state.withLock { state -> Bool in
            if state.expired || state.completed { return true }
            state.work = work
            return false
        }
        if alreadyExpired {
            work.cancel()
        }

        return work
    }
}
