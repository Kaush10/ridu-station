import Foundation
import Testing
@testable import StationCore

struct CatalogEvolutionTests {
    private func document() throws -> [String: Any] {
        let data = try CatalogJSON.encoder.encode(PublicCatalog.bundled)
        return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func decode(_ object: [String: Any]) throws -> PublicCatalog {
        try PublicCatalog.decode(JSONSerialization.data(withJSONObject: object))
    }

    @Test func newInventoryAndGradingMetadataReachConsumers() throws {
        var wire = try document()
        var agent = CatalogSample.agent(99001, "Future Agent")
        agent.merge(["rarity": "EX", "attribute": "Plasma", "specialty": "Pilot", "faction": "Lunar", "extra": true]) { _, new in new }
        var agents = try #require(wire["agents"] as? [[String: Any]])
        agents.append(agent)
        wire["agents"] = agents
        wire["patchVersion"] = "9.0"
        wire["buildOverrides"] = ["99001": ["profileAgentID": 1091, "preferredFourPiece": [31000], "futureWeight": 7]]
        wire["futureSection"] = ["value": 1]
        let catalog = try decode(wire)
        let future = try #require(catalog.agent(AgentID(99001)))
        #expect(future.attribute.rawValue == "Plasma")
        #expect(future.specialty.rawValue == "Pilot")
        #expect(future.rarity == .unknown)
        #expect(catalog.patchVersion == "9.0")
        let profile = try #require(catalog.buildProfiles[future.id])
        #expect(profile.preferredFourPiece == [31000])
        #expect(profile.substatWeights == AgentBuildProfiles.standard[AgentID(1091)]?.substatWeights)
        #expect(try PublicCatalog.decode(CatalogJSON.encoder.encode(catalog)) == catalog)
        wire["buildOverrides"] = ["99001": ["preferredFourPiece": [999999]]]
        #expect(throws: CatalogError.invalid(.invalidBuildOverride(future.id))) { try decode(wire) }
    }

    @Test func everyBundledAgentHasAPronounAndOtherCatalogsMayOmitOrExtendIt() throws {
        let bundled = PublicCatalog.bundled
        #expect(bundled.agents.filter { ![.she, .he, .they].contains($0.pronoun) }.map(\.name) == [])
        #expect(bundled.agent(AgentID(1091))?.pronoun == .she)
        #expect(bundled.agent(AgentID(1141))?.pronoun == .he)
        #expect(bundled.agent(AgentID(1301))?.pronoun == .they)

        var wire = try document()
        var later = CatalogSample.agent(99002, "Later Agent")
        later["pronoun"] = "xe"
        let agents = try #require(wire["agents"] as? [[String: Any]])
        wire["agents"] = agents + [CatalogSample.agent(99001, "Older Agent"), later]
        let catalog = try decode(wire)
        #expect(try #require(catalog.agent(AgentID(99001))).pronoun == nil)
        #expect(catalog.agent(AgentID(99002))?.pronoun?.rawValue == "xe")
    }

    @Test func unknownCombatRulesAndOptionalStatsLeaveKnownDataUsable() throws {
        var wire = try document()
        wire["codes"] = [CatalogSample.code("NEW123", regions: ["prod_future", "prod_gf_us"])]
        var set = CatalogSample.discSet(1, domain: "New Domain")
        set["twoPiece"] = ["text": "Charge +5", "stat": ["stat": "charge", "value": 5]]
        wire["discSets"] = [set, CatalogSample.discSet(2, domain: "New Domain")]
        wire["teamCombat"] = [
            "agents": ["1091": ["role": "scout", "fieldTime": "rotating", "archetype": "flight",
                                "assist": "remote", "metaTier": "new", "needs": ["ATK", "Lift"],
                                "join": [["futureTag": ["_0": true]], ["assist": ["_0": "remote"]], ["agent": ["_0": 1091]]]]],
            "bosses": ["Trial": ["openings": ["parries", "flight"], "debuffs": ["new"], "elementalStates": ["new"],
                                 "shill": ["flight": 1, "attack": 2], "weaknesses": ["Plasma"]]],
        ]
        let catalog = try decode(wire)
        #expect(catalog.codes.first?.regions == [.america])
        #expect(catalog.partner(of: 1)?.id == 2)
        #expect(catalog.discSet(1)?.twoPiece.text == "Charge +5")
        #expect(catalog.discSet(1)?.twoPiece.stat == nil)
        let agent = try #require(catalog.teamCombat.agents[AgentID(1091)])
        #expect(agent.role == .unknown && agent.fieldTime == .unknown)
        #expect(agent.needs == [.attack] && agent.join == [.agent(AgentID(1091))])
        let boss = try #require(TeamScoringEngine(catalog: catalog).boss(named: "Trial"))
        #expect(boss.openings == [.parries] && boss.shill == [.attack: .stronglyFavors])
        #expect(boss.weaknesses == [Attribute(rawValue: "Plasma")])
        set["twoPiece"] = ["text": "Charge", "stat": ["stat": "charge", "value": "five"]]
        wire["discSets"] = [set, CatalogSample.discSet(2, domain: "New Domain")]
        #expect(throws: CatalogError.malformed) { try decode(wire) }
    }
}
