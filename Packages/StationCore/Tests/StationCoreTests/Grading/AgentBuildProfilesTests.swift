import Foundation
import Testing
@testable import StationCore

struct AgentBuildProfilesTests {
    struct RosterAgent: Decodable {
        let id: Int
        let specialty: Specialty
        let attribute: Attribute?
    }

    let profiles = AgentBuildProfiles.standard

    @Test func everyAgentInTheGameRosterHasItsOwnProfile() throws {
        let roster = try JSONDecoder().decode([RosterAgent].self, from: Fixture.data("Grading/roster.json"))
        #expect(roster.count == 65)
        let missing = roster.filter { profiles[AgentID($0.id)] == nil }.map(\.id)
        #expect(missing == [])
        #expect(profiles.agentIDs == Set(roster.map { AgentID($0.id) }))
        #expect(roster.allSatisfy { profiles[AgentID($0.id)]?.coreStats.isEmpty == false })
        #expect(roster.allSatisfy { (1...2).contains(profiles[AgentID($0.id)]?.preferredFourPiece.count ?? 0) })
    }

    @Test func profilesFollowHowTheAgentIsBuiltNotTheSpecialtyLabel() throws {
        let miyabi = try #require(profiles.profile(for: AgentID(1091), specialty: .anomaly))
        #expect(miyabi.roleClass == .critDPS)
        #expect(miyabi.weight(of: .critRate) == 1.0)
        #expect(miyabi.weight(of: .anomalyProficiency) == 0.6)
        #expect(miyabi.coreStats == [.critRate, .critDMG, .anomalyProficiency, .atk])

        let nangongYu = try #require(profiles.profile(for: AgentID(1511), specialty: .stun))
        #expect(nangongYu.roleClass == .stun)
        #expect(nangongYu.weight(of: .anomalyProficiency) == 1.0)
        #expect(nangongYu.slotFour.fit(.anomalyProficiency) == .optimal)
        #expect(nangongYu.slotFour.fit(.critRate) == .offRole)

        let claret = try #require(profiles.profile(for: AgentID(1611), specialty: .armorer))
        #expect(claret.roleClass == .critDPS)
        #expect(claret.weight(of: .defPercent) == 0.85)
        #expect(claret.weight(of: .critDMG) > claret.weight(of: .critRate))
        #expect(claret.weight(of: .atkPercent) == 0)
        #expect(claret.slotSix.fit(.defPercent) == .optimal)
    }

    @Test func ruptureIgnoresPENBecauseSheerDamageIgnoresDEF() throws {
        let yixuan = try #require(profiles[AgentID(1371)])
        #expect(yixuan.roleClass == .rupture)
        #expect(yixuan.weight(of: .pen) == 0)
        #expect(yixuan.weight(of: .hpPercent) == 0.85)
        #expect(yixuan.slotFive.fit(.penRatio) == .offRole)
        #expect(profiles[AgentID(1431)]?.slotFive.fit(.penRatio) == .optimal)
        #expect(profiles[AgentID(1261)]?.slotFive.fit(.penRatio) == .optimal)
    }

    @Test func unknownAgentsFallBackOnlyWhereTheSpecialtyMapsHonestly() throws {
        let newcomer = AgentID(9991)
        #expect(profiles.profile(for: newcomer, specialty: .attack, attribute: .fire)?.roleClass == .critDPS)
        #expect(profiles.profile(for: newcomer, specialty: .attack, attribute: .fire)?.slotFive.fit(.fireDMG) == .optimal)
        #expect(profiles.profile(for: newcomer, specialty: .attack, attribute: .fire)?.slotFive.fit(.iceDMG) == .offRole)
        #expect(profiles.profile(for: newcomer, specialty: .rupture)?.weight(of: .pen) == 0)
        #expect(profiles.profile(for: newcomer, specialty: .anomaly)?.roleClass == .anomaly)
        #expect(profiles.profile(for: newcomer, specialty: .stun)?.slotSix.fit(.impactPercent) == .optimal)
        #expect(profiles.profile(for: newcomer, specialty: .support) == nil)
        #expect(profiles.profile(for: newcomer, specialty: .defense) == nil)
        #expect(profiles.profile(for: newcomer, specialty: .armorer) == nil)
        #expect(profiles.profile(for: newcomer, specialty: Specialty(rawValue: "Vanguard")) == nil)
        #expect(profiles.profile(for: newcomer, specialty: nil) == nil)
    }

    @Test func preferredTwoPiecesFollowTheStatsTheProfileValues() throws {
        let miyabi = try #require(profiles[AgentID(1091)])
        #expect(miyabi.preferredTwoPiece.isSuperset(of: [31000, 32700, 32500, 31400, 32800, 31300]))
        #expect(miyabi.preferredTwoPiece.isDisjoint(with: [33100, 31600, 32600]))
        let ratThiren = try #require(profiles[AgentID(1261)])
        #expect(ratThiren.preferredTwoPiece.isSuperset(of: [31300, 33000, 32600, 31400]))
        #expect(ratThiren.preferredTwoPiece.isDisjoint(with: [31000, 32700]))
    }

    @Test func overcapRulesExistOnlyWhereCRITIsValued() throws {
        #expect(profiles[AgentID(1091)]?.overcaps == [.critRate])
        #expect(profiles[AgentID(1261)]?.overcaps == [])
        #expect(profiles[AgentID(1611)]?.overcaps == [])
    }

    @Test func profilesRejectIllegalShapes() throws {
        let four = try #require(AgentBuildProfile.MainStatRule(optimal: [.critRate]))
        let five = try #require(AgentBuildProfile.MainStatRule(optimal: [.iceDMG]))
        let six = try #require(AgentBuildProfile.MainStatRule(optimal: [.atkPercent]))
        let legal = AgentBuildProfile(roleClass: .critDPS, substatWeights: [.critRate: 1], slotFour: four,
                                      slotFive: five, slotSix: six)
        #expect(legal != nil)
        #expect(AgentBuildProfile(roleClass: .critDPS, substatWeights: [.impactPercent: 1], slotFour: four,
                                  slotFive: five, slotSix: six) == nil)
        #expect(AgentBuildProfile(roleClass: .critDPS, substatWeights: [.critRate: 1.5], slotFour: four,
                                  slotFive: five, slotSix: six) == nil)
        #expect(AgentBuildProfile(roleClass: .critDPS, substatWeights: [.critRate: 1], slotFour: five,
                                  slotFive: five, slotSix: six) == nil)
        #expect(AgentBuildProfile.MainStatRule(optimal: []) == nil)
        #expect(KitRequirement(.atk, target: 0, label: "ATK buff") == nil)
        #expect(KitRequirement(.atkPercent, target: 30, label: "ATK buff") == nil)
    }

    @Test func coreStatOrderReflectsTheKitAcrossArchetypes() {
        #expect(profiles[AgentID(1371)]?.coreStats == [.hp, .critRate, .critDMG])
        #expect(profiles[AgentID(1611)]?.coreStats == [.def, .critRate, .critDMG])
        #expect(profiles[AgentID(1581)]?.coreStats == [.anomalyProficiency, .atk])
        #expect(profiles[AgentID(1431)]?.coreStats == [.critRate, .critDMG, .atk])
        #expect(profiles[AgentID(1411)]?.coreStats == [.anomalyMastery, .atk, .energyRegen])
        #expect(profiles[AgentID(1031)]?.coreStats == [.anomalyMastery, .energyRegen, .anomalyProficiency])
        #expect(profiles[AgentID(1161)]?.coreStats == [.impact, .energyRegen])
        #expect(profiles[AgentID(1071)]?.coreStats == [.impact])
        #expect(profiles[AgentID(1071)]?.kitRequirements.map(\.stat) == [.impact])
        #expect(profiles[AgentID(1611)]?.kitRequirements.map { ($0.stat, $0.target) }.elementsEqual(
            [(.def, 2500.0), (.critRate, 128.0)], by: ==) == true)
        #expect(profiles[AgentID(1031)]?.kitRequirements.map { ($0.stat, $0.target) }.elementsEqual(
            [(.anomalyMastery, 117.0), (.energyRegen, 2.6)], by: ==) == true)
    }

    @Test func flatRollsHaveAboutAThirdOfTheMatchingPercentRollsWeight() {
        for agent in profiles.agentIDs {
            guard let profile = profiles[agent] else { continue }
            for (flat, percent) in [(StatKind.flatATK, StatKind.atkPercent), (.flatHP, .hpPercent), (.flatDEF, .defPercent)] {
                guard profile.weight(of: percent) > 0 else { continue }
                #expect((0.30...0.35).contains(profile.weight(of: flat) / profile.weight(of: percent)))
            }
        }
        #expect(profiles[AgentID(1191)]?.weight(of: .critDMG) == 0.8)
        #expect(profiles[AgentID(1241)]?.weight(of: .critRate) == 0.8)
    }
}
