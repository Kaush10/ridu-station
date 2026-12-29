import Foundation
import StationCore
import Synchronization

public struct AgentsBoard: Hashable, Sendable {
    public struct Agent: Hashable, Identifiable, Sendable {
        public let id: AgentID
        public let name: String
        public let fullName: String
        public let rarity: Rarity?
        public let attribute: Attribute?
        public let subAttribute: CatalogAgent.SubAttribute?
        public let specialty: Specialty?
        public let level: Int
        public let mindscape: Int
        public let art: URL?
        public let face: AgentArtFace?
        public let build: AgentRoster.Read<AgentBuild>?
        public let grade: BuildGrade?
        public let isStarred: Bool
        public let changedAt: Date?
        let preferredFourPiece: Set<Int>
        var support: SupportProgress? = nil

        var canMarkSupport: Bool { build != nil && SupportProgress.eligible(specialty) }

        public var report: BuildGrade.Report? { grade?.report }
        public var tier: BuildGrade.Tier? { report?.tier }
        public var isBuilt: Bool { build?.value.discs.count == DiscSlot.allCases.count }
    }

    public struct Bangboo: Hashable, Identifiable, Sendable {
        public let id: Int
        public let name: String
        public let rarity: Rarity?
        public let level: Int
        public let rank: Int
        public let art: URL?
    }

    public struct Coming: Hashable, Identifiable, Sendable {
        public var id: String { name }
        public let name: String
        public let rarity: Rarity?
        public let attribute: Attribute?
        public let art: URL?
        public let face: AgentArtFace?
        public let opens: Date
    }

    public enum SectionKind: Hashable, Sendable {
        case starred, level60, fifties, underFifty, tier(BuildGrade.Tier), unbuilt, changed, matches, showcase, kits
    }

    public struct Section: Hashable, Identifiable, Sendable {
        public var id: SectionKind { kind }
        public let kind: SectionKind
        public let agents: [Agent]
    }

    public struct Domain: Hashable, Identifiable, Sendable {
        public var id: String { name }
        public let name: String
        public let sets: [DiscSet]
        public let suits: [(agent: Agent, set: DiscSet)]
        public let of: Int

        public static func == (a: Domain, b: Domain) -> Bool {
            a.name == b.name && a.of == b.of && a.suits.map(\.agent.id) == b.suits.map(\.agent.id)
        }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(name)
            hasher.combine(suits.map(\.agent.id))
        }
    }

    public struct Share: Hashable, Sendable {
        public let count: Int
        public let of: Int
    }

    public typealias Source = AgentsLoadState.Source

    func buildsFailure(_ inputs: PublicInputs) -> HoYoLABError? {
        guard inputs.account.isLinked, let error = inputs.agentReads.buildsError else { return nil }
        if source == .hoyolab, error == .offline, agents.allSatisfy({ $0.build != nil }) { return nil }
        return error
    }

    func loadState(_ inputs: PublicInputs) -> AgentsLoadState.Roster {
        let reads = inputs.agentReads
        let empty = source == .none ? reads.showcaseError == .unavailable : agents.isEmpty
        return .init(source: source, linked: inputs.account.isLinked, reading: reads.isReading,
                     empty: empty, error: reads.buildsError)
    }

    private final class IdentityToken: Sendable {}
    private let identity = IdentityToken()

    private struct DerivedState: Sendable {
        var gradeOverview: AgentsGradeOverview?
        var averageTier: BuildGrade.Tier??
        var starredAgents: [Agent]?
        var domain: Domain??
        var defaultAgentOrder: [AgentID]?
        var defaultAgentSet: Set<AgentID>?
    }

    private final class DerivedCache: Sendable {
        let state = Mutex(DerivedState())
    }

    /// Reuses per-agent grades across `AgentsBoard` rebuilds (star/unstar, support mark, banner open, streaming sync batches).
    final class GradeCache {
        private struct Entry {
            let build: AgentBuild
            let profile: AgentBuildProfile?
            let grade: BuildGrade
        }

        private var uid: GameUID?
        private var entries: [AgentID: Entry] = [:]

        func grade(for id: AgentID, uid: GameUID?, build: AgentBuild, profile: AgentBuildProfile?) -> BuildGrade {
            if self.uid != uid {
                self.uid = uid
                entries.removeAll(keepingCapacity: true)
            }
            if let cached = entries[id], cached.build == build, cached.profile == profile {
                return cached.grade
            }
            let computed = DiscGradingEngine.grade(build, profile: profile)
            entries[id] = Entry(build: build, profile: profile, grade: computed)
            return computed
        }
    }

    private let derived = DerivedCache()
    private let agentsByID: [AgentID: Agent]
    private let kitsByID: [AgentID: Agent]

    public let agents: [Agent]
    /// The catalog remains browsable until there are owned agents to show.
    public let kits: [Agent]
    public let bangboos: [Bangboo]
    public let coming: [Coming]
    public let source: Source
    public let starred: [AgentID]
    /// S-rank agents wearing their own W-Engine, of all S-rank agents.
    public let signatureEngines: Share
    /// Agents with their core skill at F, of those whose skills were read.
    public let coreSkillF: Share?
    public let atSixty: Int
    public let fifties: Int
    public let underFifty: Int
    public let fullBuilds: Int
    public let bangboosAtSixty: Int
    private let catalogSets: [DiscSet]

    public static func == (lhs: AgentsBoard, rhs: AgentsBoard) -> Bool {
        if lhs.identity === rhs.identity { return true }
        return lhs.source == rhs.source
            && lhs.signatureEngines == rhs.signatureEngines
            && lhs.coreSkillF == rhs.coreSkillF
            && lhs.starred == rhs.starred
            && lhs.agents == rhs.agents
            && lhs.kits == rhs.kits
            && lhs.bangboos == rhs.bangboos
            && lhs.coming == rhs.coming
            && lhs.catalogSets == rhs.catalogSets
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(source)
        hasher.combine(signatureEngines)
        hasher.combine(coreSkillF)
        hasher.combine(starred)
        hasher.combine(agents)
        hasher.combine(kits)
        hasher.combine(bangboos)
        hasher.combine(coming)
        hasher.combine(catalogSets)
    }

    struct Input: Equatable {
        let uid: GameUID?
        let roster: AgentRoster
        let catalog: PublicCatalog
        let remoteArt: Bool
        let builds: BuildSnapshotHistory
        let upcoming: [SignalBanner]
        let region: ServerRegion

        init(_ inputs: PublicInputs) {
            uid = inputs.uid
            roster = inputs.roster ?? AgentRoster()
            catalog = inputs.catalog
            remoteArt = inputs.remoteArt
            builds = inputs.archive.builds
            let region = inputs.region
            self.region = region
            upcoming = (inputs.banners?.content ?? []).filter {
                $0.channel == .exclusive && $0.window.status(at: inputs.now, on: region) == .upcoming
            }
        }
    }

    public init(_ inputs: PublicInputs, profiles: AgentBuildProfiles? = nil) {
        self.init(Input(inputs), profiles: profiles, gradeCache: nil)
    }

    init(_ input: Input, profiles: AgentBuildProfiles? = nil, gradeCache: GradeCache? = nil) {
        let roster = input.roster
        let catalog = input.catalog
        let art = input.remoteArt
        let profiles = profiles ?? catalog.buildProfiles
        let changed: [AgentID: Date] = if let uid = input.uid {
            Dictionary(input.builds.agents(for: uid).compactMap { agent in
                input.builds.snapshots(of: agent, for: uid).last.map { (agent, $0.takenAt) }
            }, uniquingKeysWith: { _, latest in latest })
        } else {
            [:]
        }

        func entry(_ id: AgentID, name: String?, level: Int?, mindscape: Int?, rarity: Rarity?, attribute: Attribute?,
                   specialty: Specialty?) -> Agent {
            let known = catalog.agent(id)
            let specialty = specialty ?? known?.specialty
            let goals = SupportProgress.eligible(specialty) ? roster.supportSkills[id] : nil
            let build = goals == nil ? roster.build(of: id) : roster.supportBuild(of: id)
            let attribute = known?.attribute ?? attribute
            let profile = profiles.profile(for: id, specialty: specialty, attribute: attribute)
            let support = goals.flatMap { skills in
                build.map { SupportProgress(build: $0.value, skills: skills, profile: profile) }
            }
            let grade: BuildGrade? = if support == nil, let build {
                gradeCache?.grade(for: id, uid: input.uid, build: build.value, profile: profile)
                    ?? DiscGradingEngine.grade(build.value, profile: profile)
            } else {
                nil
            }
            return Agent(id: id, name: name ?? known?.name ?? "Agent \(id.rawValue)",
                         fullName: known?.fullName ?? name ?? "", rarity: rarity ?? known?.rarity, attribute: attribute,
                         subAttribute: known?.subAttribute, specialty: specialty,
                         level: level ?? build?.value.level ?? 0, mindscape: mindscape ?? build?.value.mindscape ?? 0,
                         art: art ? known?.portrait : nil, face: art ? catalog.artFace(for: id) : nil, build: build,
                         grade: grade,
                         isStarred: roster.isStarred(id), changedAt: changed[id],
                         preferredFourPiece: profile?.preferredFourPiece ?? [], support: support)
        }

        if let summaries = roster.agents?.value {
            agents = summaries.map {
                entry($0.id, name: $0.name, level: $0.level, mindscape: $0.mindscape, rarity: $0.rarity,
                      attribute: $0.attribute, specialty: $0.specialty)
            }
            source = .hoyolab
        } else if let showcase = roster.showcase {
            agents = showcase.agents.map {
                entry($0, name: nil, level: nil, mindscape: nil, rarity: nil, attribute: nil, specialty: nil)
            }
            source = .showcase
        } else {
            agents = []
            source = .none
        }
        var agentsMap: [AgentID: Agent] = [:]
        agentsMap.reserveCapacity(agents.count)
        var countSixty = 0
        var countFifties = 0
        var countUnderFifty = 0
        var countFull = 0
        var coreTotal = 0
        var coreAtF = 0
        for agent in agents {
            if agentsMap[agent.id] == nil { agentsMap[agent.id] = agent }
            if agent.level >= 60 { countSixty &+= 1 }
            else if agent.level >= 50 { countFifties &+= 1 }
            else { countUnderFifty &+= 1 }
            if agent.isBuilt { countFull &+= 1 }
            if let core = agent.build?.value.skills[.core] {
                coreTotal &+= 1
                if core >= Self.coreF { coreAtF &+= 1 }
            }
        }
        agentsByID = agentsMap
        atSixty = countSixty
        fifties = countFifties
        underFifty = countUnderFifty
        fullBuilds = countFull
        let owned = Set(agentsMap.keys)
        coming = source == .hoyolab && !agents.isEmpty ? Self.coming(owned: owned, input: input) : []
        kits = agents.isEmpty ? catalog.agents
            .sorted { ($0.rarity, $0.id) > ($1.rarity, $1.id) }
            .map { entry($0.id, name: $0.name, level: nil, mindscape: nil, rarity: $0.rarity, attribute: $0.attribute,
                         specialty: $0.specialty) } : []
        var kitsMap: [AgentID: Agent] = [:]
        kitsMap.reserveCapacity(kits.count)
        for kit in kits where kitsMap[kit.id] == nil { kitsMap[kit.id] = kit }
        kitsByID = kitsMap
        bangboos = (roster.bangboos?.value ?? []).map { bangboo in
            let known = catalog.rosterBangboo(id: bangboo.id, name: bangboo.name)
            return Bangboo(id: bangboo.id, name: bangboo.name, rarity: bangboo.rarity ?? known?.rarity,
                           level: bangboo.level, rank: bangboo.rank,
                           art: art ? known.flatMap(CodexArtwork.bangbooPortrait) ?? known?.portrait : nil)
        }
        bangboosAtSixty = bangboos.count { $0.level >= 60 }
        starred = roster.starred.filter(owned.contains)
        catalogSets = catalog.discSets
        signatureEngines = Self.signatureEngines(agents, catalog: catalog)
        coreSkillF = coreTotal == 0 ? nil : Share(count: coreAtF, of: coreTotal)
    }

    public var count: Int { agents.count }

    public var averageTier: BuildGrade.Tier? {
        if let cached = derived.state.withLock({ $0.averageTier }) { return cached }
        let computed = BuildGrade.rosterTier(agents.compactMap(\.grade))
        derived.state.withLock { $0.averageTier = .some(computed) }
        return computed
    }

    /// E1: the graded agents per tier and the three closest to their next tier.
    public var gradeOverview: AgentsGradeOverview {
        if let cached = derived.state.withLock({ $0.gradeOverview }) { return cached }
        var grades: [AgentID: BuildGrade] = [:]
        grades.reserveCapacity(agents.count)
        for agent in agents {
            if let grade = agent.grade, grades[agent.id] == nil { grades[agent.id] = grade }
        }
        let overview = AgentsGradeOverview(grades: grades)
        derived.state.withLock { $0.gradeOverview = overview }
        return overview
    }

    public func count(of tier: BuildGrade.Tier) -> Int { agents.count { $0.tier == tier } }

    public var ungradedCount: Int { agents.count { $0.tier == nil } }

    public func count(of rarity: Rarity) -> Int { agents.count { $0.rarity == rarity } }

    public func agent(_ id: AgentID) -> Agent? { agentsByID[id] }

    func kit(_ id: AgentID) -> Agent? { kitsByID[id] }

    var defaultAgentOrder: [AgentID] {
        if let cached = derived.state.withLock({ $0.defaultAgentOrder }) { return cached }
        let order = AgentsOnDeck.flattened(sections(AgentsQuery())).map(\.id)
        let set = Set(order)
        derived.state.withLock {
            $0.defaultAgentOrder = order
            $0.defaultAgentSet = set
        }
        return order
    }

    var defaultAgentSet: Set<AgentID> {
        if let cached = derived.state.withLock({ $0.defaultAgentSet }) { return cached }
        let order = AgentsOnDeck.flattened(sections(AgentsQuery())).map(\.id)
        let set = Set(order)
        derived.state.withLock {
            $0.defaultAgentOrder = order
            $0.defaultAgentSet = set
        }
        return set
    }

    public func sections(_ query: AgentsQuery) -> [Section] {
        if agents.isEmpty {
            let kits = kits.filter(query.admits)
            return kits.isEmpty ? [] : [Section(kind: query.text.isEmpty ? .kits : .matches, agents: kits)]
        }
        switch source {
        case .none: return []
        case .showcase:
            let shown = agents.filter(query.admits)
            return shown.isEmpty ? [] : [Section(kind: query.text.isEmpty ? .showcase : .matches, agents: shown)]
        case .hoyolab:
            break
        }
        let matches = agents.filter(query.admits)
        if !query.text.isEmpty { return matches.isEmpty ? [] : [Section(kind: .matches, agents: ordered(matches, query))] }
        let starred = query.starredFirst ? matches.filter(\.isStarred) : []
        let rest = query.starredFirst ? matches.filter { !$0.isStarred } : matches
        let order = Dictionary(self.starred.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        var sections: [Section] = []
        switch query.sort {
        case .level:
            sections += [(SectionKind.level60, 60...Int.max), (.fifties, 50...59), (.underFifty, Int.min...49)]
                .map { kind, levels in Section(kind: kind, agents: ordered(rest.filter { levels.contains($0.level) }, query)) }
        case .grade:
            sections += BuildGrade.Tier.allCases.reversed().map { tier in
                Section(kind: .tier(tier), agents: ordered(rest.filter { $0.tier == tier }, query))
            }
            sections.append(Section(kind: .unbuilt, agents: ordered(rest.filter { $0.tier == nil }, query)))
        case .changed:
            sections.append(Section(kind: .changed, agents: ordered(rest, query)))
        }
        sections = sections.filter { !$0.agents.isEmpty }
        if !starred.isEmpty || (query.starredFirst && !query.isFiltered && !sections.isEmpty) {
            sections.insert(Section(kind: .starred, agents: starred.sorted { order[$0.id] ?? 0 < order[$1.id] ?? 0 }), at: 0)
        }
        return sections
    }

    /// Why a search found nothing: the agents the words name that a filter left out.
    public func excluded(by query: AgentsQuery) -> [Agent] {
        guard !query.text.isEmpty, query.isFiltered else { return [] }
        var words = query
        words.attributes = []
        words.specialties = []
        words.rarities = []
        words.builtOnly = false
        return (source == .none ? kits : agents).filter(words.admits)
    }

    public var searchable: Int { agents.isEmpty ? kits.count : agents.count }

    public func comingShown(_ query: AgentsQuery) -> [Coming] { query.isPlain ? coming : [] }

    private func ordered(_ agents: [Agent], _ query: AgentsQuery) -> [Agent] {
        agents.sorted { a, b in
            if query.sort == .changed, a.changedAt != b.changedAt {
                return (a.changedAt ?? .distantPast) > (b.changedAt ?? .distantPast)
            }
            if a.level != b.level { return a.level > b.level }
            let scores = (a.report?.score ?? -1, b.report?.score ?? -1)
            if scores.0 != scores.1 { return scores.0 > scores.1 }
            if a.rarity != b.rarity { return (a.rarity ?? .b) > (b.rarity ?? .b) }
            return a.name < b.name
        }
    }

    public func bangbooSections(matching text: String) -> [(title: String, bangboos: [Bangboo])] {
        let matches = bangboos.filter { text.isEmpty || $0.name.localizedStandardContains(text) }
            .sorted { ($0.level, $0.rank, $1.name) > ($1.level, $1.rank, $0.name) }
        if !text.isEmpty { return matches.isEmpty ? [] : [("Matches", matches)] }
        return [("Level 60", matches.filter { $0.level >= 60 }), ("Under 60", matches.filter { $0.level < 60 })]
            .filter { !$0.bangboos.isEmpty }
    }

    static let coreF = 7

    /// An S-rank agent's own W-Engine shares their number: agent 1371 wears engine 14137.
    static func signatureEngine(of agent: AgentID, in catalog: PublicCatalog) -> Int? {
        let id = 14_000 + agent.rawValue / 10
        return catalog.wEngine(id)?.rarity == .s ? id : nil
    }

    private static func signatureEngines(_ agents: [Agent], catalog: PublicCatalog) -> Share {
        let sRank = agents.filter { $0.rarity == .s }
        let wearing = sRank.filter { agent in
            guard let engine = agent.build?.value.engine?.id else { return false }
            return engine == signatureEngine(of: agent.id, in: catalog)
        }
        return Share(count: wearing.count, of: sRank.count)
    }

    private static func coming(owned: Set<AgentID>, input: Input) -> [Coming] {
        let catalog = input.catalog
        let region = input.region
        func known(_ name: String) -> CatalogAgent? {
            catalog.agent(named: name)
        }
        var seen = Set<String>()
        var coming: [(Coming, phase: Int, rarity: Int)] = []
        let open = input.upcoming
            .map { ($0, $0.window.interval(on: region)) }
            .sorted { ($0.1.start, $0.0.phase) < ($1.1.start, $1.0.phase) }
        for (banner, window) in open {
            for (names, rarity) in [(banner.featuredS, Rarity.s), (banner.featuredA, Rarity.a)] {
                for name in names {
                    let agent = known(name)
                    guard agent.map({ !owned.contains($0.id) }) ?? true else { continue }
                    let shown = agent?.name ?? name
                    guard seen.insert(shown).inserted else { continue }
                    coming.append((Coming(name: shown, rarity: agent?.rarity ?? rarity, attribute: agent?.attribute,
                                          art: input.remoteArt ? agent?.portrait : nil,
                                          face: input.remoteArt ? agent.flatMap { catalog.artFace(for: $0.id) } : nil,
                                          opens: window.start),
                                   0, rarity == .s ? 0 : 1))
                }
            }
        }
        for entry in catalog.coming where !(entry.agentID.map(owned.contains) ?? false) {
            guard let release = entry.expectedRelease, seen.insert(entry.name).inserted else { continue }
            let agent = entry.agentID.flatMap { catalog.agent($0) }
            coming.append((Coming(name: entry.name, rarity: entry.rarity, attribute: entry.attribute,
                                  art: input.remoteArt ? agent?.portrait : nil,
                                  face: input.remoteArt ? agent.flatMap { catalog.artFace(for: $0.id) } : nil,
                                  opens: region.clock.start(of: release)),
                           1, entry.rarity == .s ? 0 : 1))
        }
        return coming.enumerated()
            .sorted { ($0.element.phase, $0.element.rarity, $0.offset) < ($1.element.phase, $1.element.rarity, $1.offset) }
            .map(\.element.0)
    }

    /// Routine Cleanup domains by how many of `agents` want a 4-piece set they drop, then by the earliest agent served.
    public func domains(for agents: [Agent], profiles: AgentBuildProfiles? = nil) -> [Domain] {
        guard !agents.isEmpty else { return [] }
        let domains = Dictionary(grouping: catalogSets, by: \.routineCleanup.rawValue)
        var agentOrder: [AgentID: Int] = [:]
        agentOrder.reserveCapacity(agents.count)
        for (idx, agent) in agents.enumerated() where agentOrder[agent.id] == nil {
            agentOrder[agent.id] = idx
        }
        let wantedByIndex: [Set<Int>] = agents.map { agent in
            profiles?.profile(for: agent.id, specialty: agent.specialty, attribute: agent.attribute)?
                .preferredFourPiece ?? agent.preferredFourPiece
        }
        var built: [Domain] = []
        built.reserveCapacity(domains.count)
        for (name, sets) in domains {
            let sortedSets = sets.sorted { $0.id < $1.id }
            var suits: [(agent: Agent, set: DiscSet)] = []
            for (idx, agent) in agents.enumerated() {
                let wanted = wantedByIndex[idx]
                if let match = sortedSets.first(where: { wanted.contains($0.id) }) {
                    suits.append((agent, match))
                }
            }
            if !suits.isEmpty {
                built.append(Domain(name: name, sets: sortedSets, suits: suits, of: agents.count))
            }
        }
        return built.sorted { a, b in
            let firstA = agentOrder[a.suits[0].agent.id] ?? 0
            let firstB = agentOrder[b.suits[0].agent.id] ?? 0
            return (b.suits.count, firstA, a.name) < (a.suits.count, firstB, b.name)
        }
    }

    public var starredAgents: [Agent] {
        if let cached = derived.state.withLock({ $0.starredAgents }) { return cached }
        let computed = starred.compactMap(agent)
        derived.state.withLock { $0.starredAgents = computed }
        return computed
    }

    public var domain: Domain? {
        if let cached = derived.state.withLock({ $0.domain }) { return cached }
        let computed = domains(for: starredAgents).first
        derived.state.withLock { $0.domain = .some(computed) }
        return computed
    }
}

public struct AgentsQuery: Hashable, Sendable {
    public enum Sort: String, CaseIterable, Hashable, Sendable {
        case level, grade, changed
    }

    public var text = ""
    public var sort = Sort.level
    public var attributes: Set<Attribute> = []
    public var specialties: Set<Specialty> = []
    public var rarities: Set<Rarity> = []
    public var starredFirst = true
    public var builtOnly = false

    public init() {}

    public var isPlain: Bool { self == AgentsQuery() }

    public var isFiltered: Bool { !attributes.isEmpty || !specialties.isEmpty || !rarities.isEmpty || builtOnly }

    func admits(_ agent: AgentsBoard.Agent) -> Bool {
        (text.isEmpty || agent.name.localizedStandardContains(text) || agent.fullName.localizedStandardContains(text))
            && (attributes.isEmpty || agent.attribute.map(attributes.contains) == true)
            && (specialties.isEmpty || agent.specialty.map(specialties.contains) == true)
            && (rarities.isEmpty || agent.rarity.map(rarities.contains) == true)
            && (!builtOnly || agent.isBuilt)
    }
}

extension PublicCatalog {
    // New Bangboos can have official art before the catalog has their HoYoLAB ID.
    func rosterBangboo(id: Int, name: String) -> CatalogBangboo? {
        bangboo(id)
            ?? bangboos.first { $0.id == nil && $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }
}
