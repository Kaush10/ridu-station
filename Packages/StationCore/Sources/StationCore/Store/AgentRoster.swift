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

    private struct State: Hashable, Sendable {
        var agents: Read<[HoYoLABAgentSummary]>?
        var bangboos: Read<[HoYoLABBangboo]>?
        var stats: Read<HoYoLABAccountStats>?
        var showcase: Showcase?
        var buildsReadAt: Date?
        var starred: [AgentID] = []
        var supportSkills: [AgentID: Set<SkillKind>] = [:]
        var builds: [AgentID: Builds] = [:]
    }

    private final class Storage: Sendable {
        let state: State
        init(_ state: State) { self.state = state }
    }

    private static let emptyStorage = Storage(State())
    private var storage: Storage

    public var agents: Read<[HoYoLABAgentSummary]>? { storage.state.agents }
    public var bangboos: Read<[HoYoLABBangboo]>? { storage.state.bangboos }
    /// HoYoLAB `index`.
    public var stats: Read<HoYoLABAccountStats>? { storage.state.stats }
    public var showcase: Showcase? { storage.state.showcase }
    /// When HoYoLAB `avatar/info` last answered for this account.
    public var buildsReadAt: Date? { storage.state.buildsReadAt }
    public var starred: [AgentID] { storage.state.starred }
    public fileprivate(set) var supportSkills: [AgentID: Set<SkillKind>] {
        get { storage.state.supportSkills }
        set { mutate { $0.supportSkills = newValue } }
    }
    private var builds: [AgentID: Builds] { storage.state.builds }

    var rawBuilds: [AgentID: Builds] { storage.state.builds }

    mutating func clearBuildsForSkeleton() {
        guard !storage.state.builds.isEmpty else { return }
        mutate { $0.builds = [:] }
    }

    mutating func setDecodedBuilds(_ decoded: [AgentID: Builds]) {
        guard !decoded.isEmpty || !storage.state.builds.isEmpty else { return }
        mutate { $0.builds = decoded }
    }

    private mutating func mutate(_ change: (inout State) -> Void) {
        var next = storage.state
        change(&next)
        storage = Storage(next)
    }

    public init() {
        storage = Self.emptyStorage
    }

    public static func == (lhs: AgentRoster, rhs: AgentRoster) -> Bool {
        lhs.storage === rhs.storage || lhs.storage.state == rhs.storage.state
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(storage.state)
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
        Dictionary(agents?.value.compactMap { (1...60).contains($0.level) ? ($0.id, $0.level) : nil } ?? [],
                   uniquingKeysWith: { _, last in last })
    }

    public var builtAgents: [AgentID] { builds.keys.sorted() }

    public var preferredBuilds: some Sequence<AgentBuild> {
        builds.values.lazy.compactMap { $0.preferred?.value }
    }

    public func isStarred(_ agent: AgentID) -> Bool { starred.contains(agent) }

    mutating func recordAgents(_ list: [HoYoLABAgentSummary], readAt: Date, now: Date = .distantFuture) {
        guard readAt.replacesRead(at: agents?.readAt, now: now) else { return }
        mutate { $0.agents = Read(list, readAt: readAt) }
    }

    mutating func recordBangboos(_ list: [HoYoLABBangboo], readAt: Date, now: Date = .distantFuture) {
        guard readAt.replacesRead(at: bangboos?.readAt, now: now) else { return }
        mutate { $0.bangboos = Read(list, readAt: readAt) }
    }

    mutating func recordStats(_ read: HoYoLABAccountStats, readAt: Date, now: Date = .distantFuture) {
        guard readAt.replacesRead(at: stats?.readAt, now: now) else { return }
        mutate { $0.stats = Read(read, readAt: readAt) }
    }

    mutating func recordBuild(_ build: AgentBuild, readAt: Date, now: Date = .distantFuture) {
        mutate { $0.builds[build.agentID, default: Builds()].record(build, readAt: readAt, now: now) }
    }

    mutating func recordBuilds(_ builds: [AgentBuild], readAt: Date, now: Date = .distantFuture) {
        guard !builds.isEmpty else { return }
        mutate { state in
            state.builds.reserveCapacity(state.builds.count &+ builds.count)
            for build in builds {
                state.builds[build.agentID, default: Builds()].record(build, readAt: readAt, now: now)
            }
        }
    }

    mutating func recordBuildsRead(at readAt: Date, now: Date = .distantFuture) {
        guard readAt.replacesRead(at: buildsReadAt, now: now) else { return }
        mutate { $0.buildsReadAt = readAt }
    }

    mutating func recordShowcase(_ read: EnkaShowcase, readAt: Date, now: Date) {
        guard readAt.replacesRead(at: showcase?.readAt, now: now) else { return }
        let order = read.showcaseOrder ?? (read.builds.map(\.agentID) + read.unresolvedAgents)
        let next = Showcase(player: read.player, agents: order, readAt: readAt, refreshesAt: read.refreshesAt)
        mutate { $0.showcase = next }
    }

    mutating func setStarred(_ isStarred: Bool, agent: AgentID) {
        mutate { state in
            state.starred.removeAll { $0 == agent }
            if isStarred { state.starred.append(agent) }
        }
    }

    func merging(_ other: AgentRoster) -> AgentRoster {
        var next = storage.state
        if let incoming = other.agents, next.agents.map({ incoming.readAt > $0.readAt }) ?? true {
            next.agents = incoming
        }
        if let incoming = other.bangboos, next.bangboos.map({ incoming.readAt > $0.readAt }) ?? true {
            next.bangboos = incoming
        }
        if let incoming = other.stats, next.stats.map({ incoming.readAt > $0.readAt }) ?? true {
            next.stats = incoming
        }
        if let incoming = other.showcase, next.showcase.map({ incoming.readAt > $0.readAt }) ?? true {
            next.showcase = incoming
        }
        if let incoming = other.buildsReadAt, next.buildsReadAt.map({ incoming > $0 }) ?? true {
            next.buildsReadAt = incoming
        }
        next.builds.merge(other.builds) { $0.merging($1) }
        var seen = Set(next.starred)
        next.starred += other.starred.filter { seen.insert($0).inserted }
        next.supportSkills.merge(other.supportSkills) { current, _ in current }
        var merged = AgentRoster()
        merged.storage = Storage(next)
        return merged
    }
}

extension AgentRoster {
    private enum CodingKeys: String, CodingKey { case agents, bangboos, stats, showcase, buildsReadAt, starred, builds, supportSkills }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var state = State()
        state.agents = try c.decodeIfPresent(Read<[HoYoLABAgentSummary]>.self, forKey: .agents)
        state.bangboos = try c.decodeIfPresent(Read<[HoYoLABBangboo]>.self, forKey: .bangboos)
        state.stats = try c.decodeIfPresent(Read<HoYoLABAccountStats>.self, forKey: .stats)
        state.showcase = try c.decodeIfPresent(Showcase.self, forKey: .showcase)
        state.buildsReadAt = try c.decodeIfPresent(Date.self, forKey: .buildsReadAt)
        var seenStarred: Set<AgentID> = []
        state.starred = (try c.decodeIfPresent([AgentID].self, forKey: .starred) ?? []).filter {
            seenStarred.insert($0).inserted
        }
        state.supportSkills = try c.decodeIfPresent([AgentID: Set<SkillKind>].self, forKey: .supportSkills) ?? [:]
        state.builds = try c.decodeIfPresent([AgentID: Builds].self, forKey: .builds) ?? [:]
        for (agent, builds) in state.builds {
            if let enka = builds.enka?.value, enka.agentID != agent || enka.source != .enka {
                throw DecodingError.dataCorruptedError(forKey: .builds, in: c, debugDescription: "Misfiled Enka build")
            }
            if let hoyo = builds.hoyolab?.value, hoyo.agentID != agent || hoyo.source != .hoyolab {
                throw DecodingError.dataCorruptedError(forKey: .builds, in: c, debugDescription: "Misfiled HoYoLAB build")
            }
        }
        storage = Storage(state)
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

    var totalBuildCount: Int {
        var total = 0
        for roster in byUID.values {
            total &+= roster.rawBuilds.count
        }
        return total
    }

    var rawBuildsByUID: [GameUID: [AgentID: AgentRoster.Builds]] {
        var out: [GameUID: [AgentID: AgentRoster.Builds]] = [:]
        out.reserveCapacity(byUID.count)
        for (uid, roster) in byUID where !roster.rawBuilds.isEmpty {
            out[uid] = roster.rawBuilds
        }
        return out
    }

    mutating func clearBuildsForSkeleton() {
        for uid in byUID.keys {
            byUID[uid]?.clearBuildsForSkeleton()
        }
    }

    mutating func setDecodedBuilds(_ decoded: [GameUID: [AgentID: AgentRoster.Builds]]) {
        for (uid, builds) in decoded {
            byUID[uid]?.setDecodedBuilds(builds)
        }
    }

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

    mutating func recordBuilds(_ builds: [AgentBuild], for uid: GameUID, readAt: Date, now: Date) {
        byUID[uid, default: AgentRoster()].recordBuilds(builds, readAt: readAt, now: now)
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
        for idx in discs.indices {
            let mine = discs[idx]
            let theirs = other.discs[idx]
            guard mine.slot == theirs.slot,
                  mine.setID == theirs.setID, mine.level == theirs.level,
                  mine.main.stat == theirs.main.stat, mine.subs.count == theirs.subs.count
            else { return false }
            let n = mine.subs.count
            if n == 0 { continue }
            var sameOrder = true
            for i in 0..<n {
                let a = mine.subs[i].amount
                let b = theirs.subs[i].amount
                if a.stat != b.stat || a.value != b.value {
                    sameOrder = false
                    break
                }
            }
            if sameOrder { continue }
            var matched: UInt8 = 0
            for i in 0..<n {
                let a = mine.subs[i].amount
                let aVal = a.value.isFinite ? (a.value * 10).rounded() : 0
                var found = false
                for j in 0..<n where (matched & (1 << j)) == 0 {
                    let b = theirs.subs[j].amount
                    if b.stat == a.stat {
                        let bVal = b.value.isFinite ? (b.value * 10).rounded() : 0
                        if aVal == bVal {
                            matched |= 1 << j
                            found = true
                            break
                        }
                    }
                }
                if !found { return false }
            }
        }
        return true
    }
}
