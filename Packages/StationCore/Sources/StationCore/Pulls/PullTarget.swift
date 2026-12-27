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

    private enum CodingKeys: String, CodingKey { case agent, copy }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let agent = try c.decode(AgentID.self, forKey: .agent)
        let copy = try c.decode(Copy.self, forKey: .copy)
        guard let target = Self(agent: agent, copy: copy) else {
            throw DecodingError.dataCorruptedError(forKey: .copy, in: c, debugDescription: "Invalid copy level")
        }
        self = target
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

public enum PullOrderPreset: Hashable, Sendable {
    case engineFirst
    case mindscapesFirst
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

    private enum CodingKeys: String, CodingKey { case agent, mindscape, refinement }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        agent = try c.decode(AgentID.self, forKey: .agent)
        mindscape = try c.decodeIfPresent(Int.self, forKey: .mindscape)
        refinement = try c.decodeIfPresent(Int.self, forKey: .refinement)
        guard mindscape.map(PullTarget.mindscapes.contains) ?? true,
              refinement.map(PullTarget.refinements.contains) ?? true,
              mindscape != nil || refinement != nil
        else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                    debugDescription: "Invalid target plan levels"))
        }
    }

    public var targets: [PullTarget] { targets(order: .mindscapesFirst) }

    public func targets(order: PullOrderPreset) -> [PullTarget] {
        let mindscapes = (mindscape.map { Array(0...$0) } ?? []).map(PullTarget.Copy.mindscape)
        let engines = (refinement.map { Array(1...$0) } ?? []).map { PullTarget.Copy.wEngine(refinement: $0) }
        var copies = mindscapes + engines
        if order == .engineFirst, mindscapes.count > 1, !engines.isEmpty {
            let firstEngine = copies.remove(at: mindscapes.count)
            copies.insert(firstEngine, at: 1)
        }
        return copies.compactMap { PullTarget(agent: agent, copy: $0) }
    }

    public var description: String {
        (mindscape.map { "M\($0)" } ?? "") + (refinement.map { "W\($0)" } ?? "")
    }
}

public enum LimitedSignalChannel: Hashable, Sendable {
    case exclusive
    case wEngine

    public init?(_ channel: SignalChannel) {
        switch channel {
        case .exclusive: self = .exclusive
        case .wEngine: self = .wEngine
        case .stable, .bangboo: return nil
        }
    }

    public var signalChannel: SignalChannel {
        switch self {
        case .exclusive: .exclusive
        case .wEngine: .wEngine
        }
    }
}

public struct PullGoal: Hashable, Codable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable {
        case named(PullTarget)
        case generic(channel: LimitedSignalChannel, label: String?, isDuplicate: Bool)
    }

    public let id: UUID
    public let kind: Kind

    private init(id: UUID, kind: Kind) {
        self.id = id
        self.kind = kind
    }

    public static func named(_ target: PullTarget, id: UUID = UUID()) -> Self {
        Self(id: id, kind: .named(target))
    }

    public static func generic(channel: LimitedSignalChannel, label: String? = nil, isDuplicate: Bool = false,
                               id: UUID = UUID()) -> Self {
        let trimmed = label?.trimmingCharacters(in: .whitespacesAndNewlines)
        return Self(id: id, kind: .generic(channel: channel, label: trimmed?.isEmpty == true ? nil : trimmed,
                                          isDuplicate: channel == .exclusive && isDuplicate))
    }

    public var channel: SignalChannel {
        switch kind {
        case .named(let target): target.channel
        case .generic(let channel, _, _): channel.signalChannel
        }
    }

    public var namedTarget: PullTarget? {
        guard case .named(let target) = kind else { return nil }
        return target
    }

    public var displayTitle: String {
        switch kind {
        case .named(let target): target.description
        case .generic(.exclusive, let label, _): label ?? "Featured Agent"
        case .generic(.wEngine, let label, _): label ?? "Featured W-Engine"
        }
    }

    var featuredResidualSignal: Int {
        switch kind {
        case .named(let target) where target.copy == .mindscape(0):
            ResidualSignalPayout.sRankFirstAgent
        case .generic(.exclusive, _, false):
            ResidualSignalPayout.sRankFirstAgent
        case .named, .generic:
            ResidualSignalPayout.sRankNonM6
        }
    }

    func withID(_ id: UUID) -> Self { Self(id: id, kind: kind) }

    private enum CodingKeys: String, CodingKey { case id, kind, target, channel, label, isDuplicate }
    private enum KindKey: String, Codable { case named, generic }

    public init(from decoder: Decoder) throws {
        try self.init(from: decoder, fallbackID: UUID())
    }

    init(from decoder: Decoder, fallbackID: @autoclosure () -> UUID) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? fallbackID()
        switch try c.decode(KindKey.self, forKey: .kind) {
        case .named:
            self = .named(try c.decode(PullTarget.self, forKey: .target), id: id)
        case .generic:
            let rawChannel = try c.decode(SignalChannel.self, forKey: .channel)
            guard let channel = LimitedSignalChannel(rawChannel) else {
                throw DecodingError.dataCorruptedError(forKey: .channel, in: c,
                                                       debugDescription: "Unsupported generic pull channel")
            }
            self = .generic(channel: channel, label: try c.decodeIfPresent(String.self, forKey: .label),
                            isDuplicate: try c.decodeIfPresent(Bool.self, forKey: .isDuplicate) ?? false, id: id)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        switch kind {
        case .named(let target):
            try c.encode(KindKey.named, forKey: .kind)
            try c.encode(target, forKey: .target)
        case .generic(let channel, let label, let isDuplicate):
            try c.encode(KindKey.generic, forKey: .kind)
            try c.encode(channel.signalChannel, forKey: .channel)
            try c.encodeIfPresent(label, forKey: .label)
            if isDuplicate { try c.encode(true, forKey: .isDuplicate) }
        }
    }
}
