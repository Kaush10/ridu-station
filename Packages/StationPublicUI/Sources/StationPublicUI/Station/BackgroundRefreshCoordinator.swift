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

@MainActor
public final class BackgroundRefreshCoordinator {
    private static let identifier = "com.kaush.ridustation.refresh"
    private let scheduler: any BackgroundRefreshScheduling
    private let nextRefreshDate: @MainActor () async -> Date?
    private let refresh: @MainActor () async -> Void
    private var attemptedRegistration = false

    public init(scheduler: any BackgroundRefreshScheduling, nextRefreshDate: @escaping @MainActor () async -> Date?,
         refresh: @escaping @MainActor () async -> Void) {
        self.scheduler = scheduler
        self.nextRefreshDate = nextRefreshDate
        self.refresh = refresh
    }

    public convenience init(scheduler: any BackgroundRefreshScheduling, station: PublicStation,
                            refresh: @escaping @MainActor () async -> Void) {
        self.init(scheduler: scheduler, nextRefreshDate: { await station.nextBackgroundRefresh }, refresh: refresh)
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
        do {
            try await scheduler.submit(identifier: Self.identifier, earliest: earliest)
            StationLog.record(.refresh(.scheduled))
            if await nextRefreshDate() == nil { cancelPendingRefresh() }
        } catch {
            StationLog.record(.refresh(.schedulingFailed))
        }
    }

    private func cancelPendingRefresh() {
        scheduler.cancel(identifier: Self.identifier)
        StationLog.record(.refresh(.pendingCleared))
    }

    @discardableResult
    public func run(_ delivery: any BackgroundRefreshTask) -> Task<Void, Never> {
        StationLog.record(.refresh(.started))
        let completed = Atomic(false)
        let work = Task {
            await scheduleNextRefresh()
            if !Task.isCancelled {
                await refresh()
                if await nextRefreshDate() == nil { cancelPendingRefresh() }
            }
            guard !completed.exchange(true, ordering: .relaxed) else { return }
            delivery.setTaskCompleted(success: !Task.isCancelled)
            StationLog.record(.refresh(Task.isCancelled ? .cancelled : .completed))
        }
        delivery.setExpirationHandler {
            guard !completed.exchange(true, ordering: .relaxed) else { return }
            work.cancel()
            delivery.setTaskCompleted(success: false)
            StationLog.record(.refresh(.expired))
        }
        return work
    }
}
