import Foundation
import StationCore
import Synchronization
import WatchConnectivity

/// `WCSession` on the Watch. Payloads become typed values here, before they reach the main actor.
final class WCPhoneLink: NSObject, PhoneLink {
    /// Hard serialized context ceiling safely below WatchConnectivity's 65 KB application-context limit.
    nonisolated static let maxApplicationContextBytes = 56 * 1024

    private var onSnapshot: (@MainActor (WatchStationSnapshot) -> Void)?
    private nonisolated let lastDelivered = Mutex<WatchStationSnapshot?>(nil)

    func start(onSnapshot: @escaping @MainActor (WatchStationSnapshot) -> Void) {
        self.onSnapshot = onSnapshot
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        if session.activationState == .activated {
            deliver(session.receivedApplicationContext)
        } else {
            session.activate()
        }
    }

    func send(_ command: WatchCommand) async -> WatchCommandResult? {
        guard WCSession.isSupported() else { return nil }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else { return nil }
        return await withCheckedContinuation { continuation in
            let resumed = Atomic(false)
            let finish: @Sendable (WatchCommandResult?) -> Void = { result in
                guard !resumed.exchange(true, ordering: .acquiringAndReleasing) else { return }
                continuation.resume(returning: result)
            }
            session.sendMessage(WatchWire.message(command)) { reply in
                let result = (try? WatchWire.result(in: reply)) ?? .failed(message: "Update Ridu Station on iPhone")
                finish(result)
            } errorHandler: { _ in
                finish(nil)
            }
        }
    }

    /// WatchConnectivity calls its delegate off the main thread.
    nonisolated private func deliver(_ context: [String: Any]) {
        guard !context.isEmpty else { return }
        guard Self.fitsContextBudget(context) else {
            StationLog.record(.refresh(.watchSnapshotRejected))
            return
        }
        do {
            let snapshot = try WatchWire.snapshot(in: context)
            let isDuplicate = lastDelivered.withLock { previous -> Bool in
                if previous == snapshot { return true }
                previous = snapshot
                return false
            }
            guard !isDuplicate else { return }
            Task { @MainActor in onSnapshot?(snapshot) }
        } catch {
            StationLog.record(.refresh(.watchSnapshotRejected))
        }
    }

    nonisolated static func fitsContextBudget(_ context: [String: Any],
                                              maxBytes: Int = maxApplicationContextBytes) -> Bool {
        guard let data = try? PropertyListSerialization.data(fromPropertyList: context, format: .binary, options: 0) else {
            return false
        }
        return data.count <= maxBytes
    }
}

extension WCPhoneLink: WCSessionDelegate {
    /// The context the iPhone sent while the Watch app wasn't running.
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: (any Error)?) {
        guard activationState == .activated, error == nil else { return }
        deliver(session.receivedApplicationContext)
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        deliver(applicationContext)
    }
}
