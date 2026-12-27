import Testing
@testable import StationCore

/// Every kind of account a scan or a pull pick can start from.
struct RosterArchetypeTests {
    enum Archetype: String, CaseIterable {
        case guest, oneAgent, starter, noStunner, noSupport, noAnomalyPartner, noCarry, onlyCarries
        case oneElement, oneFaction, deep

        var owned: Set<AgentID> {
            let ids: [Int] = switch self {
            case .guest: []
            case .oneAgent: [1091]
            case .starter: [1011, 1031, 1081, 1131, 1151, 1281]
            case .noStunner: [1031, 1091, 1311, 1341, 1371, 1411, 1431, 1451, 1491, 1591]
            case .noSupport: [1091, 1141, 1261, 1371, 1391, 1431, 1481, 1511, 1591]
            case .noAnomalyPartner: [1091, 1311, 1371, 1391, 1411, 1431, 1451, 1481, 1491]
            case .noCarry: [1011, 1031, 1101, 1131, 1141, 1151, 1161, 1211, 1311, 1411, 1481, 1491]
            case .onlyCarries: [1041, 1191, 1241, 1321, 1431, 1461, 1551, 1591, 1631]
            case .oneElement: [1011, 1111, 1181, 1201, 1211, 1221, 1251, 1271, 1361, 1381, 1461]
            case .oneFaction: [1011, 1021, 1031, 1081, 1531]
            case .deep: PublicCatalog.bundled.agents.map(\.id.rawValue).filter { $0 <= 1511 }
            }
            return Set(ids.map(AgentID.init(_:)))
        }
    }

    private static let scorer = TeamScoringEngine()
    private static let advisor = RosterPullAdvisor(scorer: scorer)
    private let allocator = EndgameTeamAllocator(scorer: scorer)

    private static let assault = ["Sacrifice - Bringer", "Miasma Priest", "Typhon Slugger"]
    private static let shiyu = ["Ye Shiyuan the Thrall", "Wandering Hunter"]

    @Test(arguments: Archetype.allCases, [assault, shiyu])
    func everyAccountGetsSquadsItCanField(_ archetype: Archetype, bosses: [String]) throws {
        let owned = archetype.owned
        let rooms = try bosses.map { EndgameTeamAllocator.Encounter(id: $0, profile: try #require(Self.scorer.boss(named: $0))) }
        func squads(_ option: EndgameTeamAllocator.Option) -> [String: [AgentID]] {
            Dictionary(option.teams.map { ($0.encounterID, $0.agents) }, uniquingKeysWith: { first, _ in first })
        }
        for mode in [EndgameTeamAllocator.Mode.ranked, .creative()] {
            let result = try allocator.allocate(roster: owned, encounters: rooms, mode: mode)
            #expect(!result.options.isEmpty)
            for option in result.options {
                let fielded = option.teams.flatMap(\.agents)
                #expect(option.teams.map(\.encounterID) == bosses)
                #expect(Set(fielded).count == fielded.count && owned.isSuperset(of: fielded))
                switch result.source {
                case .strict:
                    #expect(option.teams.allSatisfy { $0.agents.count == 3 && $0.breakdown.legality == .legal })
                case .greedyFallback:
                    // Nobody sits out while a squad is short.
                    #expect(fielded.count == min(owned.count, bosses.count * 3))
                }
            }
            let reversed = try allocator.allocate(roster: owned, encounters: rooms.reversed(), mode: mode)
            #expect(reversed.options.map(squads) == result.options.map(squads))
        }
    }

    @Test(arguments: Archetype.allCases) func aBannerKeepsTheFullPullOrderForEveryAccount(_ archetype: Archetype) {
        let owned = archetype.owned
        let picks = Self.advisor.recommendations(for: owned)
        let limited = Set(PublicCatalog.bundled.agents.filter {
            $0.rarity == .s
                && !PublicCatalog.bundled.standardPool.agents.contains($0.id)
                && !TeamCombatCatalog.nonBannerAgents.contains($0.id)
        }.map(\.id))
        #expect(Set(picks.map(\.agentID)) == limited.subtracting(owned))
        #expect(Set(picks.map(\.agentID)).count == picks.count)
        // Two reruns and two newer agents, whichever of them this account still needs.
        let banner = Set([1311, 1401, 1601, 1661].map(AgentID.init(_:)))
        #expect(Self.advisor.recommendations(for: owned, candidates: banner) == picks.filter { banner.contains($0.agentID) })
    }

    @Test(arguments: [
        // Ellen's only missing piece is someone to open stun windows.
        (owned: [1131, 1191, 1211], missing: 1141, spare: [1031, 1311]),
        // Two stunners already open Ellen's windows, so she needs a support.
        (owned: [1141, 1191, 1251], missing: 1131, spare: [1161, 1361]),
        // A lone Anomaly carry needs a second Anomaly agent to trigger Disorder with.
        (owned: [1151, 1261, 1411], missing: 1331, spare: [1031, 1211]),
    ])
    func theMissingPartnerOutranksSparesOfTheSameTierOrBetter(owned: [Int], missing: Int, spare: [Int]) throws {
        func tier(_ id: Int) throws -> Int {
            try #require(TeamCombatCatalog.bundled.agents[AgentID(id)]?.metaTier).strength.rank
        }
        for id in spare { #expect(try tier(id) >= tier(missing)) }
        let banner = Set(([missing] + spare).map(AgentID.init(_:)))
        let picks = Self.advisor.recommendations(for: Set(owned.map(AgentID.init(_:))), candidates: banner)
        #expect(picks.first?.agentID == AgentID(missing), "\(picks.map(\.agentID))")
    }

    @Test func anAccountMissingAWholeRoleIsToldToFillIt() throws {
        func role(_ archetype: Archetype) throws -> AgentCombatProfile.Role {
            let pick = try #require(Self.advisor.recommendations(for: archetype.owned).first)
            return try #require(TeamCombatCatalog.bundled.agents[pick.agentID]).role
        }
        #expect(try role(.noCarry) == .carry)
        #expect(try [.support, .stunner].contains(role(.onlyCarries)))
        // Zhao, a Defense support, fills the same slot for Ye Shunguang.
        #expect(try [.support, .defense].contains(role(.noSupport)))
    }
}
