import Foundation

public struct AgentRoster: Hashable, Codable, Sendable {
    public struct Read<Value: Hashable & Codable & Sendable>: Hashable, Codable, Sendable {
        public let value: Value
        public let readAt: Date

        public init(_ value: Value, readAt: Date) {
            self.value = value
            self.readAt = readAt
        }
    }

    public struct Showcase: Hashable, Codable, Sendable {
        public let player: EnkaShowcase.Player
        /// In showcase order, including agents whose build Enka sent but this version could not read.
        public let agents: [AgentID]
        public let readAt: Date
        public let refreshesAt: Date
    }

    struct Builds: Hashable, Codable, Sendable {
        var enka: Read<AgentBuild>?
        var hoyolab: Read<AgentBuild>?

        /// Enka's exact rolls unless HoYoLAB has read different discs since. Enka shows the in-game showcase, which
        /// can lag the account, so HoYoLAB wins when both answered at once and disagree.
        var preferred: Read<AgentBuild>? {
            guard let enka else { return hoyolab }
            guard let hoyolab, hoyolab.readAt >= enka.readAt, !hoyolab.value.wears(sameLoadoutAs: enka.value) else {
                return enka
            }
            return hoyolab
        }

        mutating func record(_ build: AgentBuild, readAt: Date) {
            let read = Read(build, readAt: readAt)
            switch build.source {
            case .enka: enka = Self.newer(enka, read)
            case .hoyolab: hoyolab = Self.newer(hoyolab, read)
            }
        }

        func merging(_ other: Builds) -> Builds {
            Builds(enka: other.enka.map { Self.newer(enka, $0) } ?? enka,
                   hoyolab: other.hoyolab.map { Self.newer(hoyolab, $0) } ?? hoyolab)
        }

        private static func newer(_ kept: Read<AgentBuild>?, _ incoming: Read<AgentBuild>) -> Read<AgentBuild> {
            guard let kept, kept.readAt >= incoming.readAt else { return incoming }
            return kept
        }
    }

    public private(set) var agents: Read<[HoYoLABAgentSummary]>?
    public private(set) var bangboos: Read<[HoYoLABBangboo]>?
    /// HoYoLAB `index`.
    public private(set) var stats: Read<HoYoLABAccountStats>?
    public private(set) var showcase: Showcase?
    /// When HoYoLAB `avatar/info` last answered for this account.
    public private(set) var buildsReadAt: Date?
    public private(set) var starred: [AgentID]
    private var builds: [AgentID: Builds]

    public init() {
        agents = nil
        bangboos = nil
        stats = nil
        showcase = nil
        buildsReadAt = nil
        starred = []
        builds = [:]
    }

    /// The build to grade: Enka's exact rolls when they still match HoYoLAB, else HoYoLAB's read.
    public func build(of agent: AgentID) -> Read<AgentBuild>? { builds[agent]?.preferred }

    var ownedIDs: Set<AgentID> { Set(agents?.value.map(\.id) ?? builtAgents) }

    /// Each agent's level from HoYoLAB's agent list. Empty until that list is read.
    var levels: [AgentID: Int] {
        Dictionary(agents?.value.map { ($0.id, $0.level) } ?? [], uniquingKeysWith: { _, last in last })
    }

    public var builtAgents: [AgentID] { builds.keys.sorted() }

    public var preferredBuilds: some Sequence<AgentBuild> {
        builds.values.lazy.compactMap { $0.preferred?.value }
    }

    public func isStarred(_ agent: AgentID) -> Bool { starred.contains(agent) }

    mutating func recordAgents(_ list: [HoYoLABAgentSummary], readAt: Date) {
        guard agents.map({ readAt >= $0.readAt }) ?? true else { return }
        agents = Read(list, readAt: readAt)
    }

    mutating func recordBangboos(_ list: [HoYoLABBangboo], readAt: Date) {
        guard bangboos.map({ readAt >= $0.readAt }) ?? true else { return }
        bangboos = Read(list, readAt: readAt)
    }

    mutating func recordStats(_ read: HoYoLABAccountStats, readAt: Date) {
        guard stats.map({ readAt >= $0.readAt }) ?? true else { return }
        stats = Read(read, readAt: readAt)
    }

    mutating func recordBuild(_ build: AgentBuild, readAt: Date) {
        builds[build.agentID, default: Builds()].record(build, readAt: readAt)
    }

    mutating func recordBuildsRead(at readAt: Date) {
        if buildsReadAt.map({ readAt > $0 }) ?? true { buildsReadAt = readAt }
    }

    mutating func recordShowcase(_ read: EnkaShowcase, readAt: Date) {
        guard showcase.map({ readAt >= $0.readAt }) ?? true else { return }
        showcase = Showcase(player: read.player, agents: read.builds.map(\.agentID) + read.unresolvedAgents,
                            readAt: readAt, refreshesAt: read.refreshesAt)
    }

    mutating func setStarred(_ isStarred: Bool, agent: AgentID) {
        starred.removeAll { $0 == agent }
        if isStarred { starred.append(agent) }
    }

    func merging(_ other: AgentRoster) -> AgentRoster {
        var merged = self
        if let incoming = other.agents { merged.recordAgents(incoming.value, readAt: incoming.readAt) }
        if let incoming = other.bangboos { merged.recordBangboos(incoming.value, readAt: incoming.readAt) }
        if let incoming = other.stats { merged.recordStats(incoming.value, readAt: incoming.readAt) }
        if let incoming = other.showcase, merged.showcase.map({ incoming.readAt > $0.readAt }) ?? true {
            merged.showcase = incoming
        }
        if let incoming = other.buildsReadAt { merged.recordBuildsRead(at: incoming) }
        merged.builds.merge(other.builds) { $0.merging($1) }
        merged.starred += other.starred.filter { !starred.contains($0) }
        return merged
    }
}

extension AgentRoster {
    private enum CodingKeys: String, CodingKey { case agents, bangboos, stats, showcase, buildsReadAt, starred, builds }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        agents = try c.decodeIfPresent(Read<[HoYoLABAgentSummary]>.self, forKey: .agents)
        bangboos = try c.decodeIfPresent(Read<[HoYoLABBangboo]>.self, forKey: .bangboos)
        stats = try c.decodeIfPresent(Read<HoYoLABAccountStats>.self, forKey: .stats)
        showcase = try c.decodeIfPresent(Showcase.self, forKey: .showcase)
        buildsReadAt = try c.decodeIfPresent(Date.self, forKey: .buildsReadAt)
        starred = try c.decodeIfPresent([AgentID].self, forKey: .starred) ?? []
        builds = try c.decodeIfPresent([AgentID: Builds].self, forKey: .builds) ?? [:]
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(agents, forKey: .agents)
        try c.encodeIfPresent(bangboos, forKey: .bangboos)
        try c.encodeIfPresent(stats, forKey: .stats)
        try c.encodeIfPresent(showcase, forKey: .showcase)
        try c.encodeIfPresent(buildsReadAt, forKey: .buildsReadAt)
        try c.encode(starred, forKey: .starred)
        try c.encode(builds, forKey: .builds)
    }
}

public struct RosterArchive: Hashable, Codable, Sendable {
    private var byUID: [GameUID: AgentRoster]

    public init() {
        byUID = [:]
    }

    public subscript(uid: GameUID) -> AgentRoster { byUID[uid] ?? AgentRoster() }

    public mutating func recordAgents(_ agents: [HoYoLABAgentSummary], for uid: GameUID, readAt: Date) {
        byUID[uid, default: AgentRoster()].recordAgents(agents, readAt: readAt)
    }

    public mutating func recordBangboos(_ bangboos: [HoYoLABBangboo], for uid: GameUID, readAt: Date) {
        byUID[uid, default: AgentRoster()].recordBangboos(bangboos, readAt: readAt)
    }

    public mutating func recordStats(_ stats: HoYoLABAccountStats, for uid: GameUID, readAt: Date) {
        byUID[uid, default: AgentRoster()].recordStats(stats, readAt: readAt)
    }

    public mutating func setStarred(_ isStarred: Bool, agent: AgentID, for uid: GameUID) {
        byUID[uid, default: AgentRoster()].setStarred(isStarred, agent: agent)
    }

    mutating func recordBuild(_ build: AgentBuild, for uid: GameUID, readAt: Date) {
        byUID[uid, default: AgentRoster()].recordBuild(build, readAt: readAt)
    }

    mutating func recordBuildsRead(for uid: GameUID, at readAt: Date) {
        byUID[uid, default: AgentRoster()].recordBuildsRead(at: readAt)
    }

    mutating func recordShowcase(_ showcase: EnkaShowcase, for uid: GameUID, readAt: Date) {
        byUID[uid, default: AgentRoster()].recordShowcase(showcase, readAt: readAt)
    }

    func merging(_ other: RosterArchive) -> RosterArchive {
        var merged = self
        merged.byUID.merge(other.byUID) { $0.merging($1) }
        return merged
    }
}

extension AgentBuild {
    /// The same discs and W-Engine, whichever source read them: Enka and HoYoLAB round main stats and count skill
    /// levels differently, so those are left out.
    func wears(sameLoadoutAs other: AgentBuild) -> Bool {
        guard engine?.id == other.engine?.id, engine?.level == other.engine?.level,
              engine?.refinement == other.engine?.refinement, discs.count == other.discs.count
        else { return false }
        return zip(discs, other.discs).allSatisfy { mine, theirs in
            mine.slot == theirs.slot && mine.setID == theirs.setID && mine.level == theirs.level
                && mine.main.stat == theirs.main.stat
                && Dictionary(mine.subs.map { ($0.amount.stat, ($0.amount.value * 10).rounded()) },
                              uniquingKeysWith: { _, latest in latest })
                == Dictionary(theirs.subs.map { ($0.amount.stat, ($0.amount.value * 10).rounded()) },
                              uniquingKeysWith: { _, latest in latest })
        }
    }
}
