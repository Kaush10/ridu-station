import Foundation

public struct PullTarget: Hashable, Codable, Sendable, CustomStringConvertible {
    public enum Copy: Hashable, Codable, Sendable {
        case mindscape(Int)
        case wEngine(refinement: Int)
    }

    public static let mindscapes = 0...6
    public static let refinements = 1...5

    public let agent: AgentID
    public let copy: Copy

    public init?(agent: AgentID, copy: Copy) {
        switch copy {
        case .mindscape(let level): guard Self.mindscapes.contains(level) else { return nil }
        case .wEngine(let refinement): guard Self.refinements.contains(refinement) else { return nil }
        }
        self.agent = agent
        self.copy = copy
    }

    public var channel: SignalChannel {
        switch copy {
        case .mindscape: .exclusive
        case .wEngine: .wEngine
        }
    }

    public var description: String {
        switch copy {
        case .mindscape(let level): "M\(level)"
        case .wEngine(let refinement): "W\(refinement)"
        }
    }
}

public struct TargetPlan: Hashable, Codable, Sendable, CustomStringConvertible {
    public let agent: AgentID
    public let mindscape: Int?
    public let refinement: Int?

    public init?(agent: AgentID, _ text: String) {
        let pattern = /^(?:M([0-6]))?(?:W([1-5]))?$/
        guard let match = text.uppercased().wholeMatch(of: pattern), match.1 != nil || match.2 != nil else {
            return nil
        }
        self.agent = agent
        mindscape = match.1.flatMap { Int($0) }
        refinement = match.2.flatMap { Int($0) }
    }

    public var targets: [PullTarget] {
        let copies = (mindscape.map { Array(0...$0) } ?? []).map(PullTarget.Copy.mindscape)
            + (refinement.map { Array(1...$0) } ?? []).map { PullTarget.Copy.wEngine(refinement: $0) }
        return copies.compactMap { PullTarget(agent: agent, copy: $0) }
    }

    public var description: String {
        (mindscape.map { "M\($0)" } ?? "") + (refinement.map { "W\($0)" } ?? "")
    }
}

public enum PullGoal: Hashable, Sendable, Identifiable {
    case named(PullTarget)
    case generic(channel: SignalChannel, label: String? = nil)

    public static let supportedGenericChannels: Set<SignalChannel> = [.exclusive, .wEngine]

    public init?(genericChannel channel: SignalChannel, label: String? = nil) {
        guard Self.supportedGenericChannels.contains(channel) else { return nil }
        let trimmed = label?.trimmingCharacters(in: .whitespacesAndNewlines)
        self = .generic(channel: channel, label: trimmed?.isEmpty == true ? nil : trimmed)
    }

    public var isSupported: Bool {
        switch self {
        case .named: true
        case .generic(let channel, _): Self.supportedGenericChannels.contains(channel)
        }
    }

    public var channel: SignalChannel {
        switch self {
        case .named(let target): target.channel
        case .generic(let channel, _): channel
        }
    }

    public var namedTarget: PullTarget? {
        guard case .named(let target) = self else { return nil }
        return target
    }

    public var displayTitle: String {
        switch self {
        case .named(let target):
            return target.description
        case .generic(let channel, let label):
            if let label {
                let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
            switch channel {
            case .exclusive: return "Featured Agent"
            case .wEngine: return "Featured W-Engine"
            case .stable: return "Stable S-Rank"
            case .bangboo: return "S-Rank Bangboo"
            }
        }
    }

    public var id: String {
        switch self {
        case .named(let target):
            "named:\(target.agent.rawValue):\(target.description)"
        case .generic(let channel, let label):
            "generic:\(channel.rawValue):\(label ?? "")"
        }
    }
}

extension PullGoal: Codable {
    private enum CodingKeys: String, CodingKey { case kind, target, channel, label }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try c.decode(String.self, forKey: .kind)
        switch kind {
        case "named":
            self = .named(try c.decode(PullTarget.self, forKey: .target))
        case "generic":
            let channel = try c.decode(SignalChannel.self, forKey: .channel)
            let label = try c.decodeIfPresent(String.self, forKey: .label)
            guard let goal = PullGoal(genericChannel: channel, label: label) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                        debugDescription: "Unsupported generic pull channel"))
            }
            self = goal
        default:
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                    debugDescription: "Unknown pull goal kind"))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .named(let target):
            try c.encode("named", forKey: .kind)
            try c.encode(target, forKey: .target)
        case .generic(let channel, let label):
            try c.encode("generic", forKey: .kind)
            try c.encode(channel, forKey: .channel)
            try c.encodeIfPresent(label, forKey: .label)
        }
    }
}
