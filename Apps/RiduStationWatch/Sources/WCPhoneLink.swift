import Foundation
import StationCore
import WatchConnectivity

/// `WCSession` on the Watch. Payloads become typed values here, before they reach the main actor.
final class WCPhoneLink: NSObject, PhoneLink {
    private var onSnapshot: (@MainActor (WatchStationSnapshot) -> Void)?

    func start(onSnapshot: @escaping @MainActor (WatchStationSnapshot) -> Void) {
        self.onSnapshot = onSnapshot
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func send(_ command: WatchCommand) async -> WatchCommandResult? {
        let session = WCSession.default
        guard session.activationState == .activated else { return nil }
        return await withCheckedContinuation { continuation in
            session.sendMessage(WatchWire.message(command)) { reply in
                let result = (try? WatchWire.result(in: reply)) ?? .failed(message: "Update Ridu Station on iPhone")
                continuation.resume(returning: result)
            } errorHandler: { _ in
                continuation.resume(returning: nil)
            }
        }
    }

    /// WatchConnectivity calls its delegate off the main thread.
    nonisolated private func deliver(_ context: [String: Any]) {
        guard !context.isEmpty else { return }
        do {
            let snapshot = try WatchWire.snapshot(in: context)
            Task { @MainActor in onSnapshot?(snapshot) }
        } catch {
            StationDiagnostics.background.error("Ignored a Watch snapshot this build can't read")
        }
    }
}

extension WCPhoneLink: WCSessionDelegate {
    /// The context the iPhone sent while the Watch app wasn't running.
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: (any Error)?) {
        deliver(session.receivedApplicationContext)
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        deliver(applicationContext)
    }
}
