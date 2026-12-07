import BackgroundTasks
import Foundation
import StationCore
import StationPublicUI

struct SystemBackgroundRefreshScheduler: BackgroundRefreshScheduling {
    func register(identifier: String, launch: @escaping @MainActor (any BackgroundRefreshTask) -> Void) -> Bool {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
            guard let refresh = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                StationDiagnostics.background.error("Received an unexpected background task")
                return
            }
            let delivery = SystemBackgroundRefreshTask(task: refresh)
            MainActor.assumeIsolated { launch(delivery) }
        }
    }

    @concurrent nonisolated func submit(identifier: String, earliest: Date) async throws {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = earliest
        try await BGTaskScheduler.shared.submitTaskRequest(request)
    }

    func cancel(identifier: String) {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
    }
}

private nonisolated struct SystemBackgroundRefreshTask: BackgroundRefreshTask, @unchecked Sendable {
    let task: BGAppRefreshTask

    func setExpirationHandler(_ handler: @escaping @Sendable () -> Void) {
        task.expirationHandler = handler
    }

    func setTaskCompleted(success: Bool) {
        task.setTaskCompleted(success: success)
    }
}
