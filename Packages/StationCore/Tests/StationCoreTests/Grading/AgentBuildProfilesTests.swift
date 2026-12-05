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
    }

    @Test func profilesFollowHowTheAgentIsBuiltNotTheSpecialtyLabel() throws {
        let miyabi = try #require(profiles.profile(for: AgentID(1091), specialty: .anomaly))
        #expect(miyabi.roleClass == .critDPS)
        #expect(miyabi.weight(of: .critRate) == 1.0)
        #expect(miyabi.weight(of: .anomalyProficiency) == 0)

        let nangongYu = try #require(profiles.profile(for: AgentID(1511), specialty: .stun))
        #expect(nangongYu.roleClass == .stun)
        #expect(nangongYu.weight(of: .anomalyProficiency) == 1.0)
        #expect(nangongYu.slotFour.fit(.anomalyProficiency) == .optimal)
        #expect(nangongYu.slotFour.fit(.critRate) == .offRole)

        let claret = try #require(profiles.profile(for: AgentID(1611), specialty: .armorer))
        #expect(claret.roleClass == .critDPS)
        #expect(claret.weight(of: .defPercent) == 0.75)
        #expect(claret.weight(of: .atkPercent) == 0)
        #expect(claret.slotSix.fit(.defPercent) == .optimal)
    }

    @Test func ruptureIgnoresPENBecauseSheerDamageIgnoresDEF() throws {
        let yixuan = try #require(profiles[AgentID(1371)])
        #expect(yixuan.roleClass == .rupture)
        #expect(yixuan.weight(of: .pen) == 0)
        #expect(yixuan.weight(of: .hpPercent) == 0.75)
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
        #expect(miyabi.preferredTwoPiece.isSuperset(of: [31000, 32700, 32500, 31400, 32800]))
        #expect(miyabi.preferredTwoPiece.isDisjoint(with: [31300, 33100, 31600, 32600]))
        let ratThiren = try #require(profiles[AgentID(1261)])
        #expect(ratThiren.preferredTwoPiece.isSuperset(of: [31300, 33000, 32600, 31400]))
        #expect(ratThiren.preferredTwoPiece.isDisjoint(with: [31000, 32700]))
    }

    @Test func overcapRulesExistOnlyWhereCRITIsValued() throws {
        #expect(profiles[AgentID(1091)]?.overcaps == [.critRate])
        #expect(profiles[AgentID(1261)]?.overcaps == [])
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
        #expect(AgentBuildProfile.Breakpoint(.atk, cap: 0) == nil)
        #expect(AgentBuildProfile.Breakpoint(.atk, cap: 3429)?.badge == "ATK cap reached")
    }
}
