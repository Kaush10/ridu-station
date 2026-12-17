import BackgroundTasks
import Foundation
import StationCore
import StationPublicUI
import Synchronization

struct SystemBackgroundRefreshScheduler: BackgroundRefreshScheduling {
    func register(identifier: String, launch: @escaping @MainActor (any BackgroundRefreshTask) -> Void) -> Bool {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
            guard let refresh = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                StationLog.record(.refresh(.unexpectedTask))
                return
            }
            let delivery = SystemBackgroundRefreshTask(task: refresh)
            MainActor.assumeIsolated { launch(delivery) }
        }
    }

    @concurrent nonisolated func submit(identifier: String, earliest: Date) async throws {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Self.clampedEarliestDate(earliest)
        try await BGTaskScheduler.shared.submitTaskRequest(request)
    }

    func cancel(identifier: String) {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
    }

    nonisolated static func clampedEarliestDate(_ earliest: Date, now: Date = Date()) -> Date {
        max(earliest, now.addingTimeInterval(BackgroundRefreshCoordinator.minimumRefreshInterval))
    }
}

private nonisolated final class SystemBackgroundRefreshTask: BackgroundRefreshTask, @unchecked Sendable {
    private let task: BGAppRefreshTask
    private let completed = Atomic(false)

    init(task: BGAppRefreshTask) {
        self.task = task
    }

    deinit {
        completeIfNeeded(success: false)
    }

    func setExpirationHandler(_ handler: @escaping @Sendable () -> Void) {
        guard !completed.load(ordering: .acquiring) else { return }
        task.expirationHandler = { [weak self] in
            guard let self, !self.completed.load(ordering: .acquiring) else { return }
            handler()
            self.completeIfNeeded(success: false)
        }
    }

    func setTaskCompleted(success: Bool) {
        completeIfNeeded(success: success)
    }

    private func completeIfNeeded(success: Bool) {
        guard !completed.exchange(true, ordering: .acquiringAndReleasing) else { return }
        task.expirationHandler = nil
        task.setTaskCompleted(success: success)
    }
}
