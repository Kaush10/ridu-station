import Foundation

public struct AgentRoster: Hashable, Codable, Sendable {
    public struct Read<Value: Hashable & Codable & Sendable>: Hashable, Codable, Sendable {
        public let value: Value
        public let readAt: Date

        public init(_ value: Value, readAt: Date) {
            self.value = value
            self.readAt = readAt
        }

        /// A stamp after `now` came from a clock that ran ahead: this read was made before the one at `readAt`.
        func dated(before readAt: Date, ifAfter now: Date) -> Self {
            self.readAt > now ? Self(value, readAt: readAt.addingTimeInterval(-1)) : self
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

        /// Enka's exact rolls unless HoYoLAB has since read different discs, or the agent raised further. Enka shows the
        /// in-game showcase, which can lag the account, so HoYoLAB wins when both answered at once and disagree.
        var preferred: Read<AgentBuild>? {
            guard let enka else { return hoyolab }
            guard let hoyolab, hoyolab.readAt >= enka.readAt,
                  !hoyolab.value.wears(sameLoadoutAs: enka.value) || hoyolab.value.isRaised(past: enka.value)
            else { return enka }
            return hoyolab
        }

        mutating func record(_ build: AgentBuild, readAt: Date, now: Date) {
            enka = enka?.dated(before: readAt, ifAfter: now)
            hoyolab = hoyolab?.dated(before: readAt, ifAfter: now)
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
    public fileprivate(set) var supportSkills: [AgentID: Set<SkillKind>] = [:]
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

    /// A skill upgrade can leave the discs unchanged. Prefer the latest reading for support goals.
    public func supportBuild(of agent: AgentID) -> Read<AgentBuild>? {
        guard let data = builds[agent], let hoyo = data.hoyolab else { return build(of: agent) }
        if let enka = data.enka, enka.readAt > hoyo.readAt { return enka }
        return hoyo
    }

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

    mutating func recordAgents(_ list: [HoYoLABAgentSummary], readAt: Date, now: Date = .distantFuture) {
        guard readAt.replacesRead(at: agents?.readAt, now: now) else { return }
        agents = Read(list, readAt: readAt)
    }

    mutating func recordBangboos(_ list: [HoYoLABBangboo], readAt: Date, now: Date = .distantFuture) {
        guard readAt.replacesRead(at: bangboos?.readAt, now: now) else { return }
        bangboos = Read(list, readAt: readAt)
    }

    mutating func recordStats(_ read: HoYoLABAccountStats, readAt: Date, now: Date = .distantFuture) {
        guard readAt.replacesRead(at: stats?.readAt, now: now) else { return }
        stats = Read(read, readAt: readAt)
    }

    mutating func recordBuild(_ build: AgentBuild, readAt: Date, now: Date = .distantFuture) {
        builds[build.agentID, default: Builds()].record(build, readAt: readAt, now: now)
    }

    mutating func recordBuildsRead(at readAt: Date, now: Date = .distantFuture) {
        if readAt.replacesRead(at: buildsReadAt, now: now) { buildsReadAt = readAt }
    }

    mutating func recordShowcase(_ read: EnkaShowcase, readAt: Date, now: Date) {
        guard readAt.replacesRead(at: showcase?.readAt, now: now) else { return }
        showcase = Showcase(player: read.player, agents: read.builds.map(\.agentID) + read.unresolvedAgents,
                            readAt: readAt, refreshesAt: read.refreshesAt)
    }

    mutating func setStarred(_ isStarred: Bool, agent: AgentID) {
        starred.removeAll { $0 == agent }
        if isStarred { starred.append(agent) }
    }

    func merging(_ other: AgentRoster) -> AgentRoster {
        var merged = self
        if let incoming = other.agents, merged.agents.map({ incoming.readAt > $0.readAt }) ?? true {
            merged.agents = incoming
        }
        if let incoming = other.bangboos, merged.bangboos.map({ incoming.readAt > $0.readAt }) ?? true {
            merged.bangboos = incoming
        }
        if let incoming = other.stats, merged.stats.map({ incoming.readAt > $0.readAt }) ?? true {
            merged.stats = incoming
        }
        if let incoming = other.showcase, merged.showcase.map({ incoming.readAt > $0.readAt }) ?? true {
            merged.showcase = incoming
        }
        if let incoming = other.buildsReadAt, merged.buildsReadAt.map({ incoming > $0 }) ?? true {
            merged.buildsReadAt = incoming
        }
        merged.builds.merge(other.builds) { $0.merging($1) }
        var seen = Set(starred)
        merged.starred += other.starred.filter { seen.insert($0).inserted }
        merged.supportSkills.merge(other.supportSkills) { current, _ in current }
        return merged
    }
}

extension AgentRoster {
    private enum CodingKeys: String, CodingKey { case agents, bangboos, stats, showcase, buildsReadAt, starred, builds, supportSkills }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        agents = try c.decodeIfPresent(Read<[HoYoLABAgentSummary]>.self, forKey: .agents)
        bangboos = try c.decodeIfPresent(Read<[HoYoLABBangboo]>.self, forKey: .bangboos)
        stats = try c.decodeIfPresent(Read<HoYoLABAccountStats>.self, forKey: .stats)
        showcase = try c.decodeIfPresent(Showcase.self, forKey: .showcase)
        buildsReadAt = try c.decodeIfPresent(Date.self, forKey: .buildsReadAt)
        var seenStarred: Set<AgentID> = []
        starred = (try c.decodeIfPresent([AgentID].self, forKey: .starred) ?? []).filter {
            seenStarred.insert($0).inserted
        }
        supportSkills = try c.decodeIfPresent([AgentID: Set<SkillKind>].self, forKey: .supportSkills) ?? [:]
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
        if !supportSkills.isEmpty { try c.encode(supportSkills, forKey: .supportSkills) }
        try c.encode(builds, forKey: .builds)
    }
}

public struct RosterArchive: Hashable, Codable, Sendable {
    private var byUID: [GameUID: AgentRoster]

    public init() {
        byUID = [:]
    }

    public subscript(uid: GameUID) -> AgentRoster { byUID[uid] ?? AgentRoster() }

    public mutating func recordAgents(_ agents: [HoYoLABAgentSummary], for uid: GameUID, readAt: Date,
                                      now: Date = .distantFuture) {
        byUID[uid, default: AgentRoster()].recordAgents(agents, readAt: readAt, now: now)
    }

    public mutating func recordBangboos(_ bangboos: [HoYoLABBangboo], for uid: GameUID, readAt: Date,
                                        now: Date = .distantFuture) {
        byUID[uid, default: AgentRoster()].recordBangboos(bangboos, readAt: readAt, now: now)
    }

    public mutating func recordStats(_ stats: HoYoLABAccountStats, for uid: GameUID, readAt: Date,
                                     now: Date = .distantFuture) {
        byUID[uid, default: AgentRoster()].recordStats(stats, readAt: readAt, now: now)
    }

    public mutating func setSupportSkills(_ skills: Set<SkillKind>?, agent: AgentID, for uid: GameUID) {
        guard skills?.isEmpty != true else { return }
        byUID[uid, default: AgentRoster()].supportSkills[agent] = skills
    }

    public mutating func setStarred(_ isStarred: Bool, agent: AgentID, for uid: GameUID) {
        byUID[uid, default: AgentRoster()].setStarred(isStarred, agent: agent)
    }

    mutating func recordBuild(_ build: AgentBuild, for uid: GameUID, readAt: Date, now: Date) {
        byUID[uid, default: AgentRoster()].recordBuild(build, readAt: readAt, now: now)
    }

    mutating func recordBuildsRead(for uid: GameUID, at readAt: Date, now: Date) {
        byUID[uid, default: AgentRoster()].recordBuildsRead(at: readAt, now: now)
    }

    mutating func recordShowcase(_ showcase: EnkaShowcase, for uid: GameUID, readAt: Date, now: Date) {
        byUID[uid, default: AgentRoster()].recordShowcase(showcase, readAt: readAt, now: now)
    }

    func merging(_ other: RosterArchive) -> RosterArchive {
        var merged = self
        merged.byUID.merge(other.byUID) { $0.merging($1) }
        return merged
    }
}

extension AgentBuild {
    /// These never go down in the game, and Enka and HoYoLAB count them alike.
    func isRaised(past other: AgentBuild) -> Bool {
        if let core = skills[.core], let otherCore = other.skills[.core], core > otherCore { return true }
        return level > other.level || mindscape > other.mindscape
    }

    /// The same discs and W-Engine, whichever source read them: Enka and HoYoLAB round main stats and count skill
    /// levels differently, so those are left out.
    func wears(sameLoadoutAs other: AgentBuild) -> Bool {
        guard engine?.id == other.engine?.id, engine?.level == other.engine?.level,
              engine?.refinement == other.engine?.refinement, discs.count == other.discs.count
        else { return false }
        func substats(_ disc: DriveDisc) -> [StatKind: Double] {
            disc.subs.reduce(into: [:]) { values, sub in
                let value = sub.amount.value
                values[sub.amount.stat] = value.isFinite ? (value * 10).rounded() : 0
            }
        }
        return discs.allSatisfy { mine in
            guard let theirs = other.disc(in: mine.slot) else { return false }
            return mine.setID == theirs.setID && mine.level == theirs.level
                && mine.main.stat == theirs.main.stat
                && substats(mine) == substats(theirs)
        }
    }
}
