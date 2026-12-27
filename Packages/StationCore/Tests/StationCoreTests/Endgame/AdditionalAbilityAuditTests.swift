import Testing
@testable import StationCore

/// Additional Ability triggers checked against the in-game kit text on 2026-12-27.
struct AdditionalAbilityAuditTests {
    private let scorer = TeamScoringEngine()

    /// Each pair meets, or misses, only the trigger the bundled table used to get wrong.
    @Test(arguments: [
        (agent: 1021, partner: 1311, active: true),  // Nekomata: a Support
        (agent: 1101, partner: 1371, active: true),  // Koleda: a Rupture
        (agent: 1101, partner: 1611, active: true),  // Koleda: an Armorer
        (agent: 1141, partner: 1261, active: true),  // Lycaon: an Anomaly
        (agent: 1151, partner: 1371, active: true),  // Lucy: a Rupture
        (agent: 1191, partner: 1251, active: true),  // Ellen: a Stun
        (agent: 1291, partner: 1091, active: true),  // Hugo: the same attribute
        (agent: 1291, partner: 1331, active: false), // Hugo: the same faction does not count
        (agent: 1311, partner: 1371, active: true),  // Astra Yao: a Rupture
        (agent: 1331, partner: 1371, active: true),  // Vivian: the same attribute
        (agent: 1331, partner: 1291, active: false), // Vivian: the same faction does not count
        (agent: 1481, partner: 1341, active: false), // Dialyn: the same faction does not count
        (agent: 1501, partner: 1401, active: true),  // Aria: an Anomaly, since 3.1
        (agent: 1091, partner: 1561, active: true),  // Miyabi: an Anomaly, since 3.1
        (agent: 1281, partner: 1561, active: true),  // Piper: an Anomaly, since 3.1
        (agent: 1181, partner: 1561, active: true),  // Grace: an Anomaly
    ])
    func additionalAbilityFollowsTheKit(_ pair: (agent: Int, partner: Int, active: Bool)) {
        let agent = AgentID(pair.agent)
        let score = scorer.score([agent, AgentID(pair.partner)], against: .init())
        let inactive = score.reasons.contains { $0.kind == .inactiveAdditionalAbility && $0.consumer == agent }
        #expect(inactive == !pair.active)
    }

    @Test func astraYaoJoinsARuptureTeamWithoutAStunner() {
        let score = scorer.score([1371, 1311, 1451].map(AgentID.init(_:)), against: .init())
        #expect(score.legality == .legal)
        #expect(!score.reasons.contains { $0.kind == .inactiveAdditionalAbility })
    }
}
