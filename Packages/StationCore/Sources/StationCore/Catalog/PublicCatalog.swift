import Foundation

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

        init(generatedAt: Date, agents: [CatalogAgent], wEngines: [CatalogWEngine], bangboos: [CatalogBangboo],
             discSets: [DiscSet], coming: [ComingAgent], codes: [RedemptionCodeEntry],
             endgame: CatalogEndgame, standardPool: StandardPool, teamCombat: TeamCombatCatalog,
             patchVersion: String?, buildOverrides: [AgentID: CatalogBuildOverride]?,
             buildProfileOverrides: [AgentID: AgentBuildProfileOverride]) {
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

            var byAgentID: [AgentID: CatalogAgent] = [:]
            byAgentID.reserveCapacity(agents.count)
            var byName: [String: CatalogAgent] = [:]
            byName.reserveCapacity(agents.count * 2)
            // fullName fallback first, then name overrides (first match wins, matching linear scan semantics).
            for agent in agents {
                byAgentID[agent.id] = agent
                let fullKey = agent.fullName.lowercased()
                if byName[fullKey] == nil { byName[fullKey] = agent }
            }
            var seenNames: Set<String> = []
            seenNames.reserveCapacity(agents.count)
            for agent in agents {
                let nameKey = agent.name.lowercased()
                if seenNames.insert(nameKey).inserted {
                    byName[nameKey] = agent
                }
            }
            agentsByID = byAgentID
            agentsByNameKey = byName

            var byEngineID: [Int: CatalogWEngine] = [:]
            byEngineID.reserveCapacity(wEngines.count)
            var sigByAgent: [AgentID: CatalogWEngine] = [:]
            sigByAgent.reserveCapacity(wEngines.count)
            for engine in wEngines {
                byEngineID[engine.id] = engine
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
            wEnginesByID = byEngineID
            signatureWEngineByAgent = sigByAgent

            var byBangbooID: [Int: CatalogBangboo] = [:]
            byBangbooID.reserveCapacity(bangboos.count)
            for bangboo in bangboos {
                if let id = bangboo.id { byBangbooID[id] = bangboo }
            }
            bangboosByID = byBangbooID

            var bySetID: [Int: DiscSet] = [:]
            bySetID.reserveCapacity(discSets.count)
            var byDomain: [DiscSet.CleanupDomain: [DiscSet]] = [:]
            for set in discSets {
                bySetID[set.id] = set
                byDomain[set.routineCleanup, default: []].append(set)
            }
            discSetsByID = bySetID
            discSetsByDomain = byDomain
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
        if let id = agents.map(\.id).firstDuplicate { throw .invalid(.duplicateAgent(id)) }
        if let id = wEngines.map(\.id).firstDuplicate { throw .invalid(.duplicateWEngine(id)) }
        if let name = bangboos.map(\.name).firstDuplicate { throw .invalid(.duplicateBangboo(name)) }
        if let id = bangboos.compactMap(\.id).firstDuplicate { throw .invalid(.duplicateBangboo(String(id))) }
        if let id = discSets.map(\.id).firstDuplicate { throw .invalid(.duplicateDiscSet(id)) }
        let setsByDomain = Dictionary(grouping: discSets, by: \.routineCleanup)
        if let unpaired = setsByDomain.first(where: { $0.value.count != 2 })?.key {
            throw .invalid(.unpairedCleanupDomain(unpaired))
        }
        if let id = coming.compactMap(\.agentID).firstDuplicate { throw .invalid(.duplicateAgent(id)) }
        if let id = standardPool.agents.firstDuplicate { throw .invalid(.duplicateAgent(id)) }
        if let id = standardPool.wEngines.firstDuplicate { throw .invalid(.duplicateWEngine(id)) }
        if let boss = endgame.bosses.map({ CatalogEndgame.Boss.key($0.name) }).firstDuplicate {
            throw .invalid(.duplicateEndgameBoss(boss))
        }
        let agentIDs = Set(agents.map(\.id))
        if let unknown = coming.compactMap(\.agentID).first(where: { !agentIDs.contains($0) }) {
            throw .invalid(.unknownComingAgent(unknown))
        }
        if let code = codes.map(\.code).firstDuplicate { throw .invalid(.duplicateCode(code)) }
        let combatIDs = teamCombat.agents.flatMap { owner, profile in
            [owner] + profile.join.compactMap { condition in
                if case let .agent(id) = condition { return id }
                return nil
            }
        }
        if let unknown = combatIDs.sorted().first(where: { !agentIDs.contains($0) }) {
            throw .invalid(.unknownCombatAgent(unknown))
        }
        if let duplicate = teamCombat.bosses.keys.map(TeamCombatCatalog.bossKey).sorted().firstDuplicate {
            throw .invalid(.duplicateCombatBoss(duplicate))
        }
        if let buildOverrides {
            let setIDs = Set(discSets.map(\.id))
            for (id, override) in buildOverrides {
                guard agentIDs.contains(id), override.profileAgentID.map(agentIDs.contains) ?? true,
                      (override.preferredFourPiece ?? []).isSubset(of: setIDs),
                      (override.preferredTwoPiece ?? []).isSubset(of: setIDs) else {
                    throw .invalid(.invalidBuildOverride(id))
                }
            }
        }
        storage = Storage(generatedAt: generatedAt, agents: agents, wEngines: wEngines, bangboos: bangboos,
                          discSets: discSets, coming: coming, codes: codes, endgame: endgame,
                          standardPool: standardPool, teamCombat: teamCombat, patchVersion: patchVersion,
                          buildOverrides: buildOverrides, buildProfileOverrides: buildProfileOverrides)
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
            return try CatalogJSON.decoder.decode(PublicCatalog.self, from: data)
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
        storage.agentsByNameKey[name.lowercased()]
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
