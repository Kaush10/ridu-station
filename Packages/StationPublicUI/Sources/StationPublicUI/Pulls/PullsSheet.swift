import Foundation
import StationCore

/// A sheet on Pulls: `sheet=history&channel=<exclusive|wEngine|bangboo|standard>`, `sheet=import`,
/// `sheet=markPulled&target=<agent>:<M0|W1>`, `sheet=addTarget`, `sheet=wallet`, `sheet=targets`.
public enum PullsSheet: Hashable, Sendable {
    /// The pull history; nil opens the Exclusive channel.
    case history(SignalChannel?)
    case importHistory
    /// Mark a queued target pulled; nil marks the head of the queue.
    case markPulled(PullTarget?)
    case addTarget
    case wallet
    case editTargets

    var path: String {
        switch self {
        case .history(let channel): "history:\(channel.map(Self.name) ?? "")"
        case .importHistory: "import"
        case .markPulled(let target): "markPulled:\(target.map(Self.name) ?? "")"
        case .addTarget: "addTarget"
        case .wallet: "wallet"
        case .editTargets: "targets"
        }
    }

    init?(name: String, query: [String: String]) {
        switch name {
        case "history":
            guard let text = query["channel"] else { self = .history(nil); return }
            guard let channel = Self.channel(text) else { return nil }
            self = .history(channel)
        case "import": self = .importHistory
        case "markPulled":
            guard let text = query["target"] else { self = .markPulled(nil); return }
            guard let target = Self.target(text) else { return nil }
            self = .markPulled(target)
        case "addTarget": self = .addTarget
        case "wallet": self = .wallet
        case "targets": self = .editTargets
        default: return nil
        }
    }

    static let channelNames: [(SignalChannel, String)] = [
        (.exclusive, "exclusive"), (.wEngine, "wEngine"), (.bangboo, "bangboo"), (.stable, "standard"),
    ]

    static func name(_ channel: SignalChannel) -> String {
        channelNames.first { $0.0 == channel }?.1 ?? "exclusive"
    }

    static func channel(_ name: String) -> SignalChannel? {
        channelNames.first { $0.1 == name }?.0
    }

    static func name(_ target: PullTarget) -> String { "\(target.agent.rawValue):\(target)" }

    static func target(_ text: String) -> PullTarget? {
        let parts = text.split(separator: ":")
        guard parts.count == 2, let agent = Int(parts[0]), let copy = parts[1].first,
              let level = Int(parts[1].dropFirst())
        else { return nil }
        switch copy {
        case "M": return PullTarget(agent: AgentID(agent), copy: .mindscape(level))
        case "W": return PullTarget(agent: AgentID(agent), copy: .wEngine(refinement: level))
        default: return nil
        }
    }
}
