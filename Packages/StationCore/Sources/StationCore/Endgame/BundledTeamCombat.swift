extension TeamCombatCatalog {
    public static let bundled = TeamCombatCatalog(agents: agentsByID, bosses: [
        "Sacrifice - Bringer": .init(weaknesses: [.ice], resistances: [.physical],
                                   shill: [.anomaly: .stronglyFavors], openings: [.disorders],
                                   elementalStates: [.frostbite]),
        "Miasma Priest": .init(weaknesses: [.ether], resistances: [.ice],
                              shill: [.rupture: .stronglyFavors, .anomaly: .opposes], debuffs: [.buildupSlowdown]),
        "Wandering Hunter": .init(weaknesses: [.fire, .ice], resistances: [.physical],
                                 shill: [.rupture: .stronglyFavors], openings: [.parries]),
        "Notorious - Pompey": .init(weaknesses: [.fire], resistances: [.electric], openings: [.parries]),
        "Notorious - Marionette": .init(weaknesses: [.ice, .ether], shill: [.stunBurst: .stronglyFavors, .attack: .favors],
                                       openings: [.stunWindows], elementalStates: [.frostbite]),
        "Typhon Slugger": .init(weaknesses: [.electric], minimumDefensiveAssists: 2,
                               openings: [.parries, .stunWindows]),
        "Autonomous Assault Unit - Typhon Destroyer": .init(weaknesses: [.electric], minimumDefensiveAssists: 2,
                                                            openings: [.parries, .stunWindows]),
        "The Defiler": .init(weaknesses: [.electric, .physical], resistances: [.ice],
                             shill: [.aftershock: .favors], minimumDefensiveAssists: 1, openings: [.parries]),
        "Ye Shiyuan the Thrall": .init(weaknesses: [.ice, .physical, .wind], resistances: [.electric],
                                     shill: [.stunBurst: .stronglyFavors, .attack: .favors, .anomaly: .opposes],
                                     openings: [.stunWindows], debuffs: [.buildupSlowdown], elementalStates: [.frostbite]),
    ])

    private static let agentsByID = Dictionary(agentRows.map { (AgentID($0.0), $0.1) }, uniquingKeysWith: { _, last in last })

    private static let matching: [AgentCombatProfile.JoinCondition] = [.sameFaction, .sameAttribute]
    private static let stunOrSupport: [AgentCombatProfile.JoinCondition] = [.specialty(.stun), .specialty(.support)]
    private static let attackOrRupture: [AgentCombatProfile.JoinCondition] = [.specialty(.attack), .specialty(.rupture)]
    private static let anomalyOrFaction: [AgentCombatProfile.JoinCondition] = [.specialty(.anomaly), .sameFaction]

    private static let agentRows: [(Int, AgentCombatProfile)] = [
        (1011, stunner(.onField, matching, tier: .standard)),
        (1021, carry(.attack, .onField, matching, tier: .standard, needs: [.quickAssist])),
        (1031, support(matching, [.defenseReduction, .quickAssist], joined: [.etherDamage])),
        (1041, carry(.attack, .onField, matching, tier: .standard, needs: [.fireDamage])),
        (1051, carry(.rupture, .onField, stunOrSupport, tier: .exceptional, needs: [.iceDamage, .shield, .decibels])),
        (1061, carry(.stunBurst, .quickSwap, matching, tier: .standard)),
        (1071, support([.sameFaction, .assist(.defensive)], [.attack, .shield],
                       joined: [.damage], role: .defense, time: .quickSwap)),
        (1081, carry(.attack, .onField, matching, tier: .standard, assist: .evasive)),
        (1091, carry(.anomaly, .onField, [.sameFaction, .specialty(.support)], tier: .exceptional,
                     supplies: [.disorder, .freeze, .frostbite], needs: [.crit, .iceDamage, .freeze, .frostbite],
                     titled: true)),
        (1101, stunner(.quickSwap, matching, tier: .standard)),
        (1111, carry(.stunBurst, .quickSwap, matching, tier: .standard, needs: [.energy])),
        (1121, support(matching, [.shield], joined: [.crit], role: .defense, time: .quickSwap)),
        (1131, support(matching, [.attack, .quickAssist], joined: [.iceDamage])),
        (1141, stunner(.onField, matching, [.iceDamage], tier: .strong)),
        (1151, support([.sameFaction, .sameAttribute], [.attack, .quickAssist], tier: .strong)),
        (1161, stunner(.quickSwap, [.sameFaction, .specialty(.attack)], joined: [.fireDamage, .iceDamage],
                       tier: .exceptional)),
        (1171, carry(.anomaly, .offField, anomalyOrFaction, role: .subCarry, supplies: [.disorder])),
        (1181, carry(.anomaly, .quickSwap, matching, tier: .standard, assist: .evasive, supplies: [.disorder])),
        (1191, carry(.attack, .onField, matching, needs: [.iceDamage, .frostbite])),
        (1201, carry(.stunBurst, .quickSwap, [.specialty(.stun), .specialty(.anomaly)], needs: [.decibels])),
        (1211, support(matching, [.penetration], assist: .evasive)),
        (1221, carry(.anomaly, .quickSwap, [.sameAttribute, .specialty(.anomaly)], tier: .exceptional,
                     supplies: [.disorder], sameAttributeDisorder: true)),
        (1241, carry(.stunBurst, .quickSwap, [.sameFaction, .specialty(.support)], assist: .evasive,
                     needs: [.etherDamage])),
        (1251, stunner(.onField, [.sameFaction, .specialty(.attack)], tier: .strong)),
        (1261, carry(.anomaly, .onField, anomalyOrFaction, supplies: [.disorder])),
        (1271, support(matching, [.shield, .anomalyProficiency], joined: [.anomalyBuildup], role: .defense)),
        (1281, carry(.anomaly, .quickSwap, matching, tier: .standard, supplies: [.disorder])),
        (1291, carry(.stunBurst, .quickSwap, [.sameFaction, .specialty(.stun)], tier: .exceptional, needs: [.iceDamage])),
        (1301, carry(.aftershock, .offField, stunOrSupport, role: .subCarry,
                     supplies: [.aftershock, .attack], joined: [.aftershockPenetration])),
        (1311, support([.specialty(.attack), .specialty(.anomaly)], [.attack, .crit, .damage, .quickAssist, .healing],
                       tier: .exceptional, assist: .evasive)),
        (1321, carry(.stunBurst, .onField, stunOrSupport, tier: .exceptional, needs: [.fireDamage, .decibels])),
        (1331, carry(.anomaly, .offField, [.sameFaction, .specialty(.anomaly)], role: .subCarry,
                     supplies: [.disorder], needs: [.etherDamage])),
        (1351, stunner(.offField, [.sameFaction, .specialty(.attack), .specialty(.rupture)], [.aftershock],
                       tier: .standard, needs: [.aftershock, .aftershockPenetration])),
        (1361, stunner(.offField, [.sameAttribute, .specialty(.attack)], [.aftershock],
                       tier: .exceptional, needs: [.aftershock, .aftershockPenetration])),
        (1371, carry(.rupture, .onField, stunOrSupport + [.specialty(.defense)], tier: .exceptional,
                     needs: [.etherDamage, .decibels, .quickAssist], titled: true)),
        (1381, carry(.aftershock, .onField, stunOrSupport, tier: .exceptional, supplies: [.aftershock],
                     needs: [.aftershock])),
        (1391, stunner(.offField, attackOrRupture, [.crit, .decibels], tier: .exceptional)),
        (1401, carry(.anomaly, .onField, [.specialty(.anomaly), .specialty(.support)], tier: .exceptional,
                     supplies: [.disorder], sameAttributeDisorder: true)),
        (1411, support(anomalyOrFaction, [.attack, .quickAssist, .anomalyBuildup], joined: [.anomalyProficiency],
                       tier: .exceptional)),
        (1421, support([.sameFaction, .specialty(.rupture)], [.sheerForce, .quickAssist, .healing],
                       role: .defense, time: .quickSwap)),
        (1431, carry(.attack, .onField, stunOrSupport, tier: .exceptional, needs: [.decibels], titled: true)),
        (1441, carry(.rupture, .onField, stunOrSupport, tier: .standard, needs: [.fireDamage, .healing])),
        (1451, support([.specialty(.rupture), .specialty(.stun)], [.health, .sheerForce, .crit, .quickAssist],
                       tier: .exceptional)),
        (1471, carry(.rupture, .onField, stunOrSupport, needs: [.fireDamage, .decibels])),
        (1481, stunner(.quickSwap, attackOrRupture, [.decibels, .damage], tier: .exceptional)),
    ]

    private static func carry(_ archetype: AgentCombatProfile.Archetype, _ time: AgentCombatProfile.FieldTime,
                              _ join: [AgentCombatProfile.JoinCondition], role: AgentCombatProfile.Role = .carry,
                              tier: AgentCombatProfile.Tier = .strong, assist: AgentCombatProfile.Assist = .defensive,
                              supplies: Set<CombatEffect> = [], joined: Set<CombatEffect> = [],
                              needs: Set<CombatEffect> = [], sameAttributeDisorder: Bool = false,
                              titled: Bool? = nil) -> AgentCombatProfile {
        let shared: Set<CombatEffect> = archetype == .aftershock ? [.damage, .aftershockPenetration] : [.damage]
        let scaling: Set<CombatEffect> = switch archetype.family {
        case .anomaly: [.attack, .anomalyProficiency, .anomalyBuildup, .defenseReduction, .penetration, .disorder]
        case .rupture: [.health, .sheerForce, .crit, .stunWindow, .daze]
        default: [.attack, .crit, .defenseReduction, .penetration, .stunWindow, .daze]
        }
        return AgentCombatProfile(role: role, archetype: archetype, fieldTime: time, join: join, assist: assist,
                                  supplies: supplies, joinedSupplies: joined, needs: shared.union(scaling).union(needs),
                                  canDisorderSameAttribute: sameAttributeDisorder,
                                  scoringTier: tier, titledCarry: titled)
    }

    private static func stunner(_ time: AgentCombatProfile.FieldTime, _ join: [AgentCombatProfile.JoinCondition],
                                _ supplies: Set<CombatEffect> = [], joined: Set<CombatEffect> = [], tier: AgentCombatProfile.Tier,
                                needs: Set<CombatEffect> = []) -> AgentCombatProfile {
        AgentCombatProfile(role: .stunner, fieldTime: time, join: join, assist: .defensive,
                           supplies: supplies.union([.stunWindow, .daze]), joinedSupplies: joined,
                           needs: needs, scoringTier: tier)
    }

    private static func support(_ join: [AgentCombatProfile.JoinCondition], _ supplies: Set<CombatEffect>,
                                joined: Set<CombatEffect> = [], tier: AgentCombatProfile.Tier = .strong,
                                assist: AgentCombatProfile.Assist = .defensive, role: AgentCombatProfile.Role = .support,
                                time: AgentCombatProfile.FieldTime = .offField) -> AgentCombatProfile {
        AgentCombatProfile(role: role, fieldTime: time, join: join, assist: assist,
                           supplies: supplies, joinedSupplies: joined, scoringTier: tier)
    }
}
