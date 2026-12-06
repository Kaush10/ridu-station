import Foundation
import StationCore

/// The Pulls destination selected by the `sheet` query item.
/// `history` accepts an optional `channel` (exclusive, wEngine, bangboo, or standard).
/// `markPulled` accepts an optional `target` such as `1161:M0`. `markGoal` requires a `goal` UUID.
/// `planEditor` opens a new plan by default. Use `entry=catalog`, `entry=unreleased`, or `entry=edit&plan=<UUID>`.
/// `archivedPlans` opens the list. Adding `plan=<UUID>` opens the corresponding `archivedPlan`.
/// `import`, `addTarget`, `wallet`, `targets`, `forecast`, and `liveBanners` take no additional query items.
public enum PullsSheet: Hashable, Sendable {
    /// The pull history; nil opens the Exclusive channel.
    case history(SignalChannel?)
    case importHistory
    /// Mark a queued target pulled; nil marks the head of the queue.
    case markPulled(PullTarget?)
    case addTarget
    case wallet
    case editTargets
    case markGoal(UUID)
    case planEditor(PullsPlanEntry)
    case forecast
    case archivedPlans
    case archivedPlan(UUID)
    case liveBanners

    var path: String {
        switch self {
        case .history(let channel): "history:\(channel.map(Self.name) ?? "")"
        case .importHistory: "import"
        case .markPulled(let target): "markPulled:\(target.map(Self.name) ?? "")"
        case .addTarget: "addTarget"
        case .wallet: "wallet"
        case .editTargets: "targets"
        case .markGoal(let id): "markGoal:\(id)"
        case .planEditor(let entry): "planEditor:\(entry)"
        case .forecast: "forecast"
        case .archivedPlans: "archivedPlans"
        case .archivedPlan(let id): "archivedPlans:\(id)"
        case .liveBanners: "liveBanners"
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
        case "markGoal":
            guard let id = query["goal"].flatMap(UUID.init(uuidString:)) else { return nil }
            self = .markGoal(id)
        case "planEditor":
            switch query["entry"] {
            case "catalog": self = .planEditor(.catalog)
            case "unreleased": self = .planEditor(.unreleased)
            case "edit":
                guard let id = query["plan"].flatMap(UUID.init(uuidString:)) else { return nil }
                self = .planEditor(.edit(id))
            default: self = .planEditor(.new)
            }
        case "forecast": self = .forecast
        case "archivedPlans":
            if let value = query["plan"] {
                guard let id = UUID(uuidString: value) else { return nil }
                self = .archivedPlan(id)
            } else {
                self = .archivedPlans
            }
        case "liveBanners": self = .liveBanners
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

public enum PullsPlanEntry: Hashable, Sendable {
    case new, catalog, unreleased
    case edit(UUID)
}
