import Foundation
import Synchronization

public struct PublicCatalog: Hashable, Sendable {
    public static let schemaVersion = 1
    public static let defaultOTAURL = URL(string: "https://raw.githubusercontent.com/Kaush10/ridu-station/catalog-data/catalog-v1.json")!

    private final class Storage: Sendable {
        let patchVersion: String?
        let buildOverrides: [AgentID: CatalogBuildOverride]?
        let generatedAt: Date
        let agents: [CatalogAgent]
        let wEngines: [CatalogWEngine]
        let bangboos: [CatalogBangboo]
        let discSets: [DiscSet]
        let coming: [ComingAgent]
        let codes: [RedemptionCodeEntry]
        let endgame: CatalogEndgame
        let standardPool: StandardPool
        let teamCombat: TeamCombatCatalog
        let buildProfileOverrides: [AgentID: AgentBuildProfileOverride]

        // Pre-built O(1) lookup indexes.
        let agentsByID: [AgentID: CatalogAgent]
        let agentsByNameKey: [String: CatalogAgent]
        let wEnginesByID: [Int: CatalogWEngine]
        let signatureWEngineByAgent: [AgentID: CatalogWEngine]
        let bangboosByID: [Int: CatalogBangboo]
        let discSetsByID: [Int: DiscSet]
        let discSetsByDomain: [DiscSet.CleanupDomain: [DiscSet]]
        let cachedBuildProfiles = Mutex<AgentBuildProfiles?>(nil)

        init(generatedAt: Date, agents: [CatalogAgent], wEngines: [CatalogWEngine], bangboos: [CatalogBangboo],
             discSets: [DiscSet], coming: [ComingAgent], codes: [RedemptionCodeEntry],
             endgame: CatalogEndgame, standardPool: StandardPool, teamCombat: TeamCombatCatalog,
             patchVersion: String?, buildOverrides: [AgentID: CatalogBuildOverride]?,
             buildProfileOverrides: [AgentID: AgentBuildProfileOverride],
             agentsByID: [AgentID: CatalogAgent], agentsByNameKey: [String: CatalogAgent],
             wEnginesByID: [Int: CatalogWEngine], signatureWEngineByAgent: [AgentID: CatalogWEngine],
             bangboosByID: [Int: CatalogBangboo], discSetsByID: [Int: DiscSet],
             discSetsByDomain: [DiscSet.CleanupDomain: [DiscSet]]) {
            self.patchVersion = patchVersion
            self.buildOverrides = buildOverrides
            self.generatedAt = generatedAt
            self.agents = agents
            self.wEngines = wEngines
            self.bangboos = bangboos
            self.discSets = discSets
            self.coming = coming
            self.codes = codes
            self.endgame = endgame
            self.standardPool = standardPool
            self.teamCombat = teamCombat
            self.buildProfileOverrides = buildProfileOverrides
            self.agentsByID = agentsByID
            self.agentsByNameKey = agentsByNameKey
            self.wEnginesByID = wEnginesByID
            self.signatureWEngineByAgent = signatureWEngineByAgent
            self.bangboosByID = bangboosByID
            self.discSetsByID = discSetsByID
            self.discSetsByDomain = discSetsByDomain
        }
    }

    private let storage: Storage

    public var patchVersion: String? { storage.patchVersion }
    public var buildOverrides: [AgentID: CatalogBuildOverride]? { storage.buildOverrides }
    public var generatedAt: Date { storage.generatedAt }
    public var agents: [CatalogAgent] { storage.agents }
    public var wEngines: [CatalogWEngine] { storage.wEngines }
    public var bangboos: [CatalogBangboo] { storage.bangboos }
    public var discSets: [DiscSet] { storage.discSets }
    public var coming: [ComingAgent] { storage.coming }
    public var codes: [RedemptionCodeEntry] { storage.codes }
    public var endgame: CatalogEndgame { storage.endgame }
    /// The S-ranks a limited channel gives when its 50/50 is lost.
    public var standardPool: StandardPool { storage.standardPool }
    public var teamCombat: TeamCombatCatalog { storage.teamCombat }
    public var buildProfileOverrides: [AgentID: AgentBuildProfileOverride] { storage.buildProfileOverrides }

    func cachedBuildProfiles(_ build: () -> AgentBuildProfiles) -> AgentBuildProfiles {
        if let cached = storage.cachedBuildProfiles.withLock({ $0 }) {
            return cached
        }
        let computed = build()
        return storage.cachedBuildProfiles.withLock { slot in
            if let existing = slot { return existing }
            slot = computed
            return computed
        }
    }

    public static func == (lhs: PublicCatalog, rhs: PublicCatalog) -> Bool {
        if lhs.storage === rhs.storage { return true }
        let a = lhs.storage, b = rhs.storage
        return a.patchVersion == b.patchVersion
            && a.buildOverrides == b.buildOverrides
            && a.generatedAt == b.generatedAt
            && a.agents == b.agents
            && a.wEngines == b.wEngines
            && a.bangboos == b.bangboos
            && a.discSets == b.discSets
            && a.coming == b.coming
            && a.codes == b.codes
            && a.endgame == b.endgame
            && a.standardPool == b.standardPool
            && a.teamCombat == b.teamCombat
            && a.buildProfileOverrides == b.buildProfileOverrides
    }

    public func hash(into hasher: inout Hasher) {
        let s = storage
        hasher.combine(s.patchVersion)
        hasher.combine(s.buildOverrides)
        hasher.combine(s.generatedAt)
        hasher.combine(s.agents)
        hasher.combine(s.wEngines)
        hasher.combine(s.bangboos)
        hasher.combine(s.discSets)
        hasher.combine(s.coming)
        hasher.combine(s.codes)
        hasher.combine(s.endgame)
        hasher.combine(s.standardPool)
        hasher.combine(s.teamCombat)
        hasher.combine(s.buildProfileOverrides)
    }

    public init(generatedAt: Date, agents: [CatalogAgent], wEngines: [CatalogWEngine], bangboos: [CatalogBangboo],
                discSets: [DiscSet], coming: [ComingAgent], codes: [RedemptionCodeEntry],
                endgame: CatalogEndgame = .none, standardPool: StandardPool = .none,
                teamCombat: TeamCombatCatalog = .init(), patchVersion: String? = nil,
                buildOverrides: [AgentID: CatalogBuildOverride]? = nil,
                buildProfileOverrides: [AgentID: AgentBuildProfileOverride] = [:]) throws(CatalogError) {
        var byAgentID = Dictionary<AgentID, CatalogAgent>(minimumCapacity: agents.count)
        for agent in agents {
            guard byAgentID.updateValue(agent, forKey: agent.id) == nil else {
                throw .invalid(.duplicateAgent(agent.id))
            }
        }

        var byEngineID = Dictionary<Int, CatalogWEngine>(minimumCapacity: wEngines.count)
        var sigByAgent = Dictionary<AgentID, CatalogWEngine>(minimumCapacity: wEngines.count)
        for engine in wEngines {
            guard byEngineID.updateValue(engine, forKey: engine.id) == nil else {
                throw .invalid(.duplicateWEngine(engine.id))
            }
            if let owner = engine.signatureAgent {
                if let existing = sigByAgent[owner] {
                    if existing.rarity != .s && engine.rarity == .s {
                        sigByAgent[owner] = engine
                    }
                } else {
                    sigByAgent[owner] = engine
                }
            }
        }

        var seenBangbooNames = Set<String>(minimumCapacity: bangboos.count)
        for bangboo in bangboos {
            guard seenBangbooNames.insert(bangboo.name).inserted else {
                throw .invalid(.duplicateBangboo(bangboo.name))
            }
        }
        var byBangbooID = Dictionary<Int, CatalogBangboo>(minimumCapacity: bangboos.count)
        for bangboo in bangboos {
            if let id = bangboo.id {
                guard byBangbooID.updateValue(bangboo, forKey: id) == nil else {
                    throw .invalid(.duplicateBangboo(String(id)))
                }
            }
        }

        var bySetID = Dictionary<Int, DiscSet>(minimumCapacity: discSets.count)
        var byDomain = Dictionary<DiscSet.CleanupDomain, [DiscSet]>(minimumCapacity: discSets.count / 2 + 1)
        for set in discSets {
            guard bySetID.updateValue(set, forKey: set.id) == nil else {
                throw .invalid(.duplicateDiscSet(set.id))
            }
            byDomain[set.routineCleanup, default: []].append(set)
        }
        for (domain, pair) in byDomain where pair.count != 2 {
            throw .invalid(.unpairedCleanupDomain(domain))
        }

        var seenComing = Set<AgentID>(minimumCapacity: coming.count)
        for entry in coming {
            if let id = entry.agentID, !seenComing.insert(id).inserted {
                throw .invalid(.duplicateAgent(id))
            }
        }
        if !standardPool.agents.isEmpty {
            var seenPoolAgents = Set<AgentID>(minimumCapacity: standardPool.agents.count)
            for id in standardPool.agents {
                guard seenPoolAgents.insert(id).inserted else { throw .invalid(.duplicateAgent(id)) }
            }
        }
        if !standardPool.wEngines.isEmpty {
            var seenPoolEngines = Set<Int>(minimumCapacity: standardPool.wEngines.count)
            for id in standardPool.wEngines {
                guard seenPoolEngines.insert(id).inserted else { throw .invalid(.duplicateWEngine(id)) }
            }
        }
        if endgame.canonicalBossByKey.count != endgame.bossKeys.count {
            var seenBossKeys = Set<String>(minimumCapacity: endgame.bossKeys.count)
            for key in endgame.bossKeys {
                guard seenBossKeys.insert(key).inserted else { throw .invalid(.duplicateEndgameBoss(key)) }
            }
        }
        for entry in coming {
            if let id = entry.agentID, byAgentID[id] == nil {
                throw .invalid(.unknownComingAgent(id))
            }
        }
        if !codes.isEmpty {
            var seenCodes = Set<String>(minimumCapacity: codes.count)
            for entry in codes {
                guard seenCodes.insert(entry.code).inserted else { throw .invalid(.duplicateCode(entry.code)) }
            }
        }
        if !teamCombat.agents.isEmpty {
            var smallestUnknown: AgentID?
            for (owner, profile) in teamCombat.agents {
                if byAgentID[owner] == nil {
                    if smallestUnknown == nil || owner < smallestUnknown! { smallestUnknown = owner }
                }
                for condition in profile.join {
                    if case let .agent(id) = condition, byAgentID[id] == nil {
                        if smallestUnknown == nil || id < smallestUnknown! { smallestUnknown = id }
                    }
                }
            }
            if let unknown = smallestUnknown {
                throw .invalid(.unknownCombatAgent(unknown))
            }
        }
        if !teamCombat.bosses.isEmpty {
            if let duplicate = teamCombat.bosses.keys.map(TeamCombatCatalog.bossKey).sorted().firstDuplicate {
                throw .invalid(.duplicateCombatBoss(duplicate))
            }
        }
        if let buildOverrides {
            for (id, override) in buildOverrides {
                guard byAgentID[id] != nil,
                      override.profileAgentID.map({ byAgentID[$0] != nil }) ?? true,
                      override.preferredFourPiece?.allSatisfy({ bySetID[$0] != nil }) ?? true,
                      override.preferredTwoPiece?.allSatisfy({ bySetID[$0] != nil }) ?? true else {
                    throw .invalid(.invalidBuildOverride(id))
                }
            }
        }

        var byName = Dictionary<String, CatalogAgent>(minimumCapacity: agents.count * 2)
        for agent in agents {
            let nameKey = Self.fastLowercased(agent.name)
            if byName[nameKey] == nil { byName[nameKey] = agent }
        }
        for agent in agents where agent.fullName != agent.name {
            let fullKey = Self.fastLowercased(agent.fullName)
            if byName[fullKey] == nil { byName[fullKey] = agent }
        }

        storage = Storage(generatedAt: generatedAt, agents: agents, wEngines: wEngines, bangboos: bangboos,
                          discSets: discSets, coming: coming, codes: codes, endgame: endgame,
                          standardPool: standardPool, teamCombat: teamCombat, patchVersion: patchVersion,
                          buildOverrides: buildOverrides, buildProfileOverrides: buildProfileOverrides,
                          agentsByID: byAgentID, agentsByNameKey: byName, wEnginesByID: byEngineID,
                          signatureWEngineByAgent: sigByAgent, bangboosByID: byBangbooID,
                          discSetsByID: bySetID, discSetsByDomain: byDomain)
    }

    @inline(__always)
    private static func fastLowercased(_ text: String) -> String {
        if let fast = text.utf8.withContiguousStorageIfAvailable({ buf -> String? in
            guard let ptr = buf.baseAddress else { return text }
            let n = buf.count
            var hasUpper = false
            var i = 0
            while i < n {
                let b = ptr[i]
                if b >= 0x80 { return nil }
                if b >= 0x41 && b <= 0x5A { hasUpper = true }
                i &+= 1
            }
            if !hasUpper { return text }
            return String(unsafeUninitializedCapacity: n) { dst in
                var k = 0
                while k < n {
                    let b = ptr[k]
                    dst[k] = (b >= 0x41 && b <= 0x5A) ? (b &+ 32) : b
                    k &+= 1
                }
                return n
            }
        }) {
            if let result = fast { return result }
            return text.lowercased()
        }
        var hasUpper = false
        for b in text.utf8 {
            if b >= 0x80 { return text.lowercased() }
            if b >= 0x41 && b <= 0x5A { hasUpper = true }
        }
        if !hasUpper { return text }
        let count = text.utf8.count
        return String(unsafeUninitializedCapacity: count) { buf in
            var idx = 0
            for b in text.utf8 {
                buf[idx] = (b >= 0x41 && b <= 0x5A) ? (b &+ 32) : b
                idx &+= 1
            }
            return count
        }
    }

    public static let bundled: PublicCatalog = {
        do {
            return try decode(CatalogResource.data("catalog.json"))
        } catch {
            preconditionFailure("Bundled catalog is unreadable: \(error)")
        }
    }()

    public static func decode(_ data: Data) throws(CatalogError) -> PublicCatalog {
        do {
            let catalog = try FastCatalogParser.decode(data) ?? CatalogJSON.decoder.decode(PublicCatalog.self, from: data)
            // A published catalog must stand alone. In-memory projections can omit unused inventory.
            guard !catalog.agents.isEmpty,
                  catalog.standardPool.agents.allSatisfy({ catalog.agent($0) != nil }),
                  catalog.standardPool.wEngines.allSatisfy({ catalog.wEngine($0) != nil }) else {
                throw CatalogError.malformed
            }
            return catalog
        } catch let error as CatalogError {
            throw error
        } catch {
            throw .malformed
        }
    }

    public func agent(_ id: AgentID) -> CatalogAgent? {
        storage.agentsByID[id]
    }

    public func agent(named name: String) -> CatalogAgent? {
        storage.agentsByNameKey[Self.fastLowercased(name)]
            ?? storage.agents.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
            ?? storage.agents.first { $0.fullName.caseInsensitiveCompare(name) == .orderedSame }
    }

    public func bangboo(_ id: Int) -> CatalogBangboo? {
        storage.bangboosByID[id]
    }

    public var codexAgents: (released: [CatalogAgent], coming: [ComingAgent]) {
        let comingIDs = Set(coming.compactMap { $0.agentID ?? agent(named: $0.name)?.id })
        return (agents.filter { !comingIDs.contains($0.id) }, coming)
    }

    public func bossPortrait(named name: String, intel: BossIntel? = nil, recordedArt: URL? = nil) -> URL? {
        guard !CatalogEndgame.containsTripleQuestionMark(CatalogEndgame.Boss.key(name)) else { return nil }
        let local = Self.bundled.endgame.boss(named: name)
        let boss = endgame.boss(named: name) ?? local.flatMap { endgame.boss(named: $0.name) }
        return boss?.portraitURL.flatMap(CompanionURL.https) ?? local?.portraitURL
            ?? intel?.portraitURL.flatMap(CompanionURL.https) ?? recordedArt.flatMap(CompanionURL.https)
    }

    public func wEngine(_ id: Int) -> CatalogWEngine? {
        storage.wEnginesByID[id]
    }

    public func signatureWEngine(of agent: AgentID) -> CatalogWEngine? {
        storage.signatureWEngineByAgent[agent]
    }

    public func discSet(_ id: Int) -> DiscSet? {
        storage.discSetsByID[id]
    }

    public func discSets(in domain: DiscSet.CleanupDomain) -> [DiscSet] {
        storage.discSetsByDomain[domain] ?? []
    }

    public func partner(of setID: Int) -> DiscSet? {
        guard let set = storage.discSetsByID[setID] else { return nil }
        return storage.discSetsByDomain[set.routineCleanup]?.first { $0.id != setID }
    }

    public func redeemableCodes(on region: ServerRegion, at now: Date) -> [RedemptionCodeEntry] {
        codes.filter { $0.isRedeemable(on: region, at: now) }
    }
}

extension PublicCatalog: Codable {
    private enum CodingKeys: String, CodingKey {
        case patchVersion, buildOverrides
        case schemaVersion, generatedAt, agents, wEngines, bangboos, discSets, coming, codes, endgame, standardPool, teamCombat
        case buildProfiles
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let version = try c.decode(Int.self, forKey: .schemaVersion)
        guard version == Self.schemaVersion else { throw CatalogError.unsupportedSchema(version) }
        try self.init(generatedAt: try c.decode(Date.self, forKey: .generatedAt),
                      agents: try c.decode([CatalogAgent].self, forKey: .agents),
                      wEngines: try c.decode([CatalogWEngine].self, forKey: .wEngines),
                      bangboos: try c.decode([CatalogBangboo].self, forKey: .bangboos),
                      discSets: try c.decode([DiscSet].self, forKey: .discSets),
                      coming: try c.decode([ComingAgent].self, forKey: .coming),
                      codes: try c.decode([RedemptionCodeEntry].self, forKey: .codes),
                      endgame: try c.decodeIfPresent(CatalogEndgame.self, forKey: .endgame) ?? .none,
                      standardPool: try c.decodeIfPresent(StandardPool.self, forKey: .standardPool) ?? .none,
                      teamCombat: try c.decodeIfPresent(TeamCombatCatalog.self, forKey: .teamCombat) ?? .init(),
                      patchVersion: try c.decodeIfPresent(String.self, forKey: .patchVersion),
                      buildOverrides: try c.decodeIfPresent([AgentID: CatalogBuildOverride].self, forKey: .buildOverrides),
                      buildProfileOverrides: (try? c.decode(CatalogBuildProfileOverrides.self, forKey: .buildProfiles))?.rows ?? [:])
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(patchVersion, forKey: .patchVersion)
        try c.encodeIfPresent(buildOverrides, forKey: .buildOverrides)
        try c.encode(Self.schemaVersion, forKey: .schemaVersion)
        try c.encode(generatedAt, forKey: .generatedAt)
        try c.encode(agents, forKey: .agents)
        try c.encode(wEngines, forKey: .wEngines)
        try c.encode(bangboos, forKey: .bangboos)
        try c.encode(discSets, forKey: .discSets)
        try c.encode(coming, forKey: .coming)
        try c.encode(codes, forKey: .codes)
        if endgame != .none { try c.encode(endgame, forKey: .endgame) }
        if standardPool != .none { try c.encode(standardPool, forKey: .standardPool) }
        if teamCombat != .init() { try c.encode(teamCombat, forKey: .teamCombat) }
        if !buildProfileOverrides.isEmpty { try c.encode(buildProfileOverrides, forKey: .buildProfiles) }
    }
}

enum CatalogJSON {
    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }
}

private extension Array where Element: Hashable {
    var firstDuplicate: Element? {
        var seen = Set<Element>()
        return first { !seen.insert($0).inserted }
    }
}
