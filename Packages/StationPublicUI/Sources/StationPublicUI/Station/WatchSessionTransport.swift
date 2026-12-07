import Foundation
import StationCore
#if os(iOS)
import WatchConnectivity
#endif

nonisolated public enum WatchActivationState: Hashable, Sendable {
    case notActivated, inactive, activated
}

nonisolated public struct WatchSessionStatus: Hashable, Sendable {
    public var activationState: WatchActivationState
    public var isPaired: Bool
    public var isWatchAppInstalled: Bool
    public var isReachable: Bool

    public init(activationState: WatchActivationState = .notActivated, isPaired: Bool = false,
                isWatchAppInstalled: Bool = false, isReachable: Bool = false) {
        self.activationState = activationState
        self.isPaired = isPaired
        self.isWatchAppInstalled = isWatchAppInstalled
        self.isReachable = isReachable
    }

    var canReceive: Bool { activationState == .activated && isPaired && isWatchAppInstalled }
}

/// What a session reports to its owner.
public protocol WatchSessionHandler: AnyObject {
    func watchSessionChanged(_ status: WatchSessionStatus, error: String?)
    func watchSessionReceived(_ command: WatchCommand) async -> WatchCommandResult
}

/// The part of `WCSession` the bridge uses.
public protocol WatchSessionTransport: AnyObject {
    /// The last context sent, which the system keeps across launches.
    var applicationContext: [String: Any] { get }
    func activate(handler: any WatchSessionHandler)
    func updateApplicationContext(_ context: [String: Any]) throws
}

#if os(iOS)
final class WCSessionTransport: NSObject, WatchSessionTransport {
    private weak var handler: (any WatchSessionHandler)?

    static func ifSupported() -> WCSessionTransport? {
        WCSession.isSupported() ? WCSessionTransport() : nil
    }

    var applicationContext: [String: Any] { WCSession.default.applicationContext }

    func activate(handler: any WatchSessionHandler) {
        self.handler = handler
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func updateApplicationContext(_ context: [String: Any]) throws {
        try WCSession.default.updateApplicationContext(context)
    }

    /// WatchConnectivity calls its delegate off the main thread.
    nonisolated private func report(_ session: WCSession, error: (any Error)? = nil) {
        let state: WatchActivationState = switch session.activationState {
        case .activated: .activated
        case .inactive: .inactive
        default: .notActivated
        }
        let status = WatchSessionStatus(activationState: state, isPaired: session.isPaired,
                                        isWatchAppInstalled: session.isWatchAppInstalled, isReachable: session.isReachable)
        let message = error?.localizedDescription
        Task { @MainActor in handler?.watchSessionChanged(status, error: message) }
    }
}

extension WCSessionTransport: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: (any Error)?) {
        report(session, error: error)
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {
        report(session)
    }

    /// The player switched watches: activate again for the new one.
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        report(session)
        session.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        report(session)
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        report(session)
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        let command = WatchWire.command(in: message)
        nonisolated(unsafe) let reply = replyHandler
        Task { @MainActor in
            let result: WatchCommandResult = if let command, let handler {
                await handler.watchSessionReceived(command)
            } else {
                .failed(message: "Update Ridu Station on iPhone")
            }
            reply(WatchWire.reply(result))
        }
    }
}
#endif
