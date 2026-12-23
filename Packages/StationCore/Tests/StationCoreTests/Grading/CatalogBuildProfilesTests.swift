import Foundation
import Testing
@testable import StationCore

struct CatalogBuildProfilesTests {
    @Test func catalogUpdatesAnExistingProfileAndAddsAPatchAgent() throws {
        var support = CatalogSample.agent(9991, "Patch support")
        support["specialty"] = "Support"
        let remielle = try #require(PublicCatalog.bundled.agent(AgentID(1581)))
        let remielleData = try JSONEncoder().encode(remielle)
        let released = try #require(try JSONSerialization.jsonObject(with: remielleData) as? [String: Any])
        let payload = CatalogSample.json(agents: [released, support])
        let catalog = try decode(payload, overrides: [
            "1581": [
                "preferredFourPiece": [32600],
                "preferredTwoPiece": [31300, 33000],
                "substatWeights": ["anomalyProficiency": 0.9, "atkPercent": 1],
                "coreStats": ["atk", "anomalyProficiency"],
                "kitRequirements": [["stat": "atk", "target": 4500, "label": "Patch ATK target"]],
            ] as [String: Any],
            "9991": [
                "roleClass": "supportBreakpoint",
                "substatWeights": ["hpPercent": 1, "flatHP": 0.33],
                "slotFour": ["optimal": ["hpPercent"]],
                "slotFive": ["optimal": ["hpPercent"]],
                "slotSix": ["optimal": ["energyRegenPercent"]],
                "coreStats": ["hp", "energyRegen"],
                "kitRequirements": [["stat": "hp", "target": 20_000, "label": "Patch HP target"]],
            ] as [String: Any],
        ])

        let build = try GradingFixtures.build(1581)
        let profile = try #require(catalog.buildProfiles[build.agentID])
        #expect(profile.roleClass == .anomaly)
        #expect(profile.slotSix.fit(.atkPercent) == .optimal)
        #expect(profile.preferredFourPiece == [32600])
        #expect(profile.preferredTwoPiece == [31300, 33000])
        #expect(profile.coreStats == [.atk, .anomalyProficiency])
        #expect(profile.weight(of: .flatATK) == 0)
        #expect(profile.kitRequirements.first?.evaluate(build)?.remaining == 456)
        let report = try #require(DiscGradingEngine.grade(build, profile: profile).report)
        #expect(isClose(report.effectiveRolls, 23.7))
        #expect(report.adjustments.contains { $0.reason == .fourPiece(setID: 34100, .offProfile) })

        let patch = try #require(catalog.buildProfiles[AgentID(9991)])
        #expect(patch.coreStats == [.hp, .energyRegen])
        #expect(patch.slotSix.fit(.energyRegenPercent) == .optimal)
        #expect(patch.kitRequirements.first?.target == 20_000)
        #expect(catalog.buildProfiles[AgentID(1451)]?.kitRequirements.first?.target == 24_000)

        let encoded = try CatalogJSON.encoder.encode(catalog)
        #expect(try PublicCatalog.decode(encoded) == catalog)
    }

    @Test func olderOrMalformedFeedsKeepTheOfflineProfileAndOtherValidRows() throws {
        let base = AgentBuildProfiles.standard
        let data = CatalogSample.json(agents: [
            CatalogSample.agent(1091, "Miyabi"),
            CatalogSample.agent(1261, "Fixture anomaly"),
            CatalogSample.agent(1371, "Yixuan"),
        ])
        let legacy = try PublicCatalog.decode(data)
        #expect(legacy.buildProfileOverrides.isEmpty)
        #expect(legacy.buildProfiles == base)
        #expect(try decode(data, overrides: [42]).buildProfiles == base)

        let mixed = try decode(data, overrides: [
            "1091": ["coreStats": ["retiredStat"]],
            "1261": ["substatWeights": ["anomalyProficiency": 9]],
            "1371": ["preferredTwoPiece": [], "kitRequirements": []],
            "9991": ["preferredFourPiece": [34100]],
            "not-an-agent": ["preferredFourPiece": [34100]],
        ])
        #expect(mixed.buildProfiles[AgentID(1091)] == base[AgentID(1091)])
        #expect(mixed.buildProfiles[AgentID(1261)] == base[AgentID(1261)])
        #expect(mixed.buildProfiles[AgentID(1371)]?.preferredTwoPiece == [])
        #expect(mixed.buildProfiles[AgentID(1371)]?.preferredFourPiece == [33100])
        #expect(mixed.buildProfiles[AgentID(9991)] == nil)

        let invalidTarget = try decode(data, overrides: [
            "1091": ["kitRequirements": [["stat": "critRate", "target": -80, "label": "Invalid target"]]],
        ])
        #expect(invalidTarget.buildProfiles[AgentID(1091)]?.kitRequirements.first?.target == 80)
        let invalidMain = try decode(data, overrides: ["1091": ["slotSix": ["optimal": ["critRate"]]]])
        #expect(invalidMain.buildProfiles[AgentID(1091)]?.slotSix.fit(.atkPercent) == .optimal)
    }

    @Test func anUpdateThatRestatesAProfileLeavesItAlone() throws {
        for agent in PublicCatalog.bundled.agents {
            guard let base = AgentBuildProfiles.standard[agent.id] else { continue }
            let row = AgentBuildProfileOverride(preferredFourPiece: base.preferredFourPiece)
            #expect(row.profile(over: base, specialty: agent.specialty) == base, "\(agent.name)")
        }
    }

    @Test func anUpdateKeepsAnAgentsOwnCRITCap() throws {
        let data = CatalogSample.json(agents: [CatalogSample.agent(1431, "Ye Shunguang")])
        let catalog = try decode(data, overrides: ["1431": ["preferredFourPiece": [33500]]])
        let build = try GradingFixtures.build(1431)
        let report = try #require(DiscGradingEngine.grade(build, profile: catalog.buildProfiles[build.agentID]).report)
        #expect(report.diagnostics.contains { diagnostic in
            if case .overcapped(.critRate, _, let limit, _) = diagnostic { limit == 50 } else { false }
        })
    }

    private func decode(_ base: Data, overrides: Any) throws -> PublicCatalog {
        var document = try #require(try JSONSerialization.jsonObject(with: base) as? [String: Any])
        document["buildProfiles"] = overrides
        return try PublicCatalog.decode(JSONSerialization.data(withJSONObject: document))
    }
}
