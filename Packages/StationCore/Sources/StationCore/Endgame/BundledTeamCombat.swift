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
        "Autonomous Assault Unit - Typhon Destroyer": .init(weaknesses: [.electric, .wind], minimumDefensiveAssists: 2,
                                                            openings: [.parries, .stunWindows]),
        "The Defiler": .init(weaknesses: [.electric, .physical], resistances: [.ice],
                             shill: [.aftershock: .favors], minimumDefensiveAssists: 1, openings: [.parries]),
        // 3.4 Phase I stage buffs: Temper (Armorer DEF, Fire DMG) and Encircle (Anomaly ATK, Ice and Ether DMG).
        "Newborn Chain - Nameless Kelim": .init(weaknesses: [.fire], resistances: [.ice], shill: [.armorer: .favors],
            minimumDefensiveAssists: 1, openings: [.parries], buffedAttributes: [.fire]),
        "Phaethon of the Scorched Horizon": .init(weaknesses: [.wind, .ice], resistances: [.physical],
            shill: [.anomaly: .favors], openings: [.vortex], elementalStates: [.windswept], buffedAttributes: [.ice, .ether]),
        "Etheric Other - Truvia": .init(weaknesses: [.fire], resistances: [.ice],
            shill: [.anomaly: .favors], minimumDefensiveAssists: 1, openings: [.parries, .stunWindows],
            buffedAttributes: [.ice, .ether]),
        "Discordant Solo - Vesper": .init(weaknesses: [.ether, .wind], resistances: [.ice, .fire],
            shill: [.anomaly: .stronglyFavors], openings: [.parries, .stunWindows]),
        "Girtablullu": .init(weaknesses: [.wind], shill: [.anomaly: .stronglyFavors],
            openings: [.vortex, .parries, .stunWindows]),
        "Integrated - Girtablullu": .init(weaknesses: [.wind, .fire], shill: [.armorer: .favors, .anomaly: .favors]),
        "Infernal Revenant": .init(weaknesses: [.wind, .ice], resistances: [.physical],
            minimumDefensiveAssists: 1, openings: [.parries]),
        "Kusarikku": .init(weaknesses: [.fire, .electric], resistances: [.ice],
            shill: [.armorer: .favors], minimumDefensiveAssists: 1, openings: [.parries]),
        "Integrated - Kusarikku": .init(weaknesses: [.fire], resistances: [.ice],
            shill: [.armorer: .favors], minimumDefensiveAssists: 1, openings: [.parries]),
        "Rewritten - Sanguine Sweeper": .init(weaknesses: [.wind, .fire], resistances: [.physical],
            shill: [.armorer: .favors], openings: [.parries, .stunWindows]),
        "Unknown Corruption Complex": .init(weaknesses: [.electric, .ether], shill: [.stunBurst: .favors]),
        "Primordial Nightmare - \"The Creator\"": .init(weaknesses: [.physical], resistances: [.ice, .ether],
            shill: [.attack: .favors, .anomaly: .opposes], openings: [.parries]),
        "Miasmic Fiend - Unfathomable": .init(weaknesses: [.physical, .ether], resistances: [.fire],
            shill: [.anomaly: .favors], openings: [.disorders]),
        "Integrated - Phaethon of the Scorched Horizon": .init(weaknesses: [.electric], resistances: [.physical],
            shill: [.armorer: .stronglyFavors], openings: [.parries]),
        "Integrated - Girtablullu - Stagnant Aberrant": .init(weaknesses: [.fire], shill: [.armorer: .stronglyFavors, .anomaly: .favors]),
        "Dead End Butcher": .init(weaknesses: [.ice, .ether], shill: [.attack: .favors, .anomaly: .opposes],
            openings: [.stunWindows]),
        "Notorious - Dead End Butcher": .init(weaknesses: [.ice, .ether], shill: [.anomaly: .stronglyFavors],
            openings: [.disorders], debuffs: [.dazeSlowdown]),
        "Ye Shiyuan the Thrall": .init(weaknesses: [.ice, .physical, .wind], resistances: [.electric],
                                     shill: [.stunBurst: .stronglyFavors, .attack: .favors, .anomaly: .opposes],
                                     openings: [.stunWindows], debuffs: [.buildupSlowdown], elementalStates: [.frostbite]),
    ])

    /// Permanently free story units that are not pulled from limited Signal Search banners.
    public static let nonBannerAgents: Set<AgentID> = [AgentID(1551)]

    private static let agentsByID = Dictionary(agentRows.map { (AgentID($0.0), $0.1) }, uniquingKeysWith: { _, last in last })

    private static let matching: [AgentCombatProfile.JoinCondition] = [.sameFaction, .sameAttribute]
    private static let stunOrSupport: [AgentCombatProfile.JoinCondition] = [.specialty(.stun), .specialty(.support)]
    private static let attackOrRupture: [AgentCombatProfile.JoinCondition] = [.specialty(.attack), .specialty(.rupture)]
    /// Armorer clears field these agents for their core kits, though an Armorer does not trigger the Additional Ability.
    private static let armorers: [AgentCombatProfile.JoinCondition] = [.specialty(.armorer)]
    private static let anomalyOrFaction: [AgentCombatProfile.JoinCondition] = [.specialty(.anomaly), .sameFaction]

    // Prydwen 3.4 Shiyu Defense and Deadly Assault tiers, 2026-12-02. Kafka is unranked.
    // Additional Ability triggers match the in-game kit text as of 2026-12-27; Kafka's kit is not live yet.
    // Version 3.1 added Anomaly teammates to the triggers of Miyabi, Piper, and Aria.
    private static let agentRows: [(Int, AgentCombatProfile)] = [
        (1011, stunner(.onField, matching, tier: .t3)),
        (1021, carry(.attack, .onField, matching + [.specialty(.support)], tier: .t1, needs: [.quickAssist])),
        (1031, support(matching, [.defenseReduction, .quickAssist, .crit], joined: [.etherDamage], tier: .t0_5)),
        (1041, carry(.attack, .onField, matching, tier: .t1, needs: [.fireDamage])),
        (1051, carry(.rupture, .onField, stunOrSupport, tier: .t0_5, needs: [.iceDamage, .shield, .decibels, .etherVeil])),
        (1061, carry(.stunBurst, .quickSwap, matching, tier: .t2)),
        (1071, support([.sameFaction, .assist(.defensive)], [.attack, .shield],
                       joined: [.damage], tier: .t2, role: .defense, time: .quickSwap)),
        (1081, carry(.attack, .onField, matching, tier: .t2, assist: .evasive)),
        (1091, carry(.anomaly, .onField, anomalyOrFaction + [.specialty(.support)], tier: .t0_5,
                     supplies: [.disorder, .freeze, .frostbite], needs: [.crit, .iceDamage, .freeze, .frostbite],
                     titled: true)),
        (1101, stunner(.quickSwap, matching + [.specialty(.rupture), .specialty(.armorer)], tier: .t1_5)),
        (1111, carry(.stunBurst, .quickSwap, matching, tier: .t3, needs: [.energy])),
        (1121, support(matching, [.shield], joined: [.crit], tier: .t3, role: .defense, time: .quickSwap)),
        (1131, support(matching, [.attack, .quickAssist], joined: [.iceDamage], tier: .t1_5)),
        (1141, stunner(.onField, matching + [.specialty(.anomaly)], [.iceDamage], tier: .t1)),
        (1151, support(matching + [.specialty(.rupture)], [.attack, .quickAssist], tier: .t2)),
        (1161, stunner(.quickSwap, [.sameFaction, .specialty(.attack)], [.fireIceResistanceReduction],
                       joined: [.fireDamage, .iceDamage],
                       tier: .t1)),
        (1171, carry(.anomaly, .offField, anomalyOrFaction, role: .subCarry, tier: .t0_5, supplies: [.disorder], needs: [.fireDamage])),
        (1181, carry(.anomaly, .quickSwap, matching + [.specialty(.anomaly)], tier: .t1, assist: .evasive, supplies: [.disorder])),
        (1191, carry(.attack, .onField, matching + [.specialty(.stun)], tier: .t1_5, needs: [.iceDamage, .frostbite])),
        (1201, carry(.stunBurst, .quickSwap, [.specialty(.stun), .specialty(.anomaly)], tier: .t1, needs: [.decibels])),
        (1211, support(matching, [.penetration, .attack, .defense], tier: .t0_5, assist: .evasive, beside: armorers)),
        (1221, carry(.anomaly, .quickSwap, [.sameAttribute, .specialty(.anomaly)], tier: .t1,
                     supplies: [.disorder], sameAttributeDisorder: true)),
        (1241, carry(.stunBurst, .quickSwap, [.sameFaction, .specialty(.support)], tier: .t1_5, assist: .evasive,
                     needs: [.etherDamage])),
        (1251, stunner(.onField, [.sameFaction, .specialty(.attack)], tier: .t1_5)),
        (1261, carry(.anomaly, .onField, anomalyOrFaction, tier: .t1, supplies: [.disorder])),
        (1271, support(matching, [.shield, .anomalyProficiency], joined: [.anomalyBuildup], tier: .t3, role: .defense)),
        (1281, carry(.anomaly, .quickSwap, matching + [.specialty(.anomaly)], tier: .t1, supplies: [.disorder], joined: [.damage])),
        (1291, carry(.stunBurst, .quickSwap, [.sameAttribute, .specialty(.stun)], tier: .t1_5, needs: [.iceDamage])),
        (1301, carry(.aftershock, .offField, stunOrSupport, role: .subCarry, tier: .t1,
                     supplies: [.aftershock, .attack], joined: [.aftershockPenetration], needs: [.fireDamage])),
        (1311, support(attackOrRupture + [.specialty(.anomaly)], [.attack, .crit, .damage, .quickAssist, .healing],
                       tier: .t0_5, assist: .evasive)),
        (1321, carry(.stunBurst, .onField, stunOrSupport, tier: .t1, needs: [.fireDamage, .decibels])),
        (1331, carry(.anomaly, .offField, [.sameAttribute, .specialty(.anomaly)], role: .subCarry, tier: .t0_5,
                     supplies: [.disorder], needs: [.etherDamage])),
        (1341, support([.specialty(.attack), .specialty(.anomaly), .specialty(.support)], [.attack, .health, .quickAssist, .etherVeil],
                       joined: [.damage], tier: .t0_5, role: .defense)),
        (1351, stunner(.offField, [.sameFaction, .specialty(.attack), .specialty(.rupture)], [.aftershock],
                       tier: .t2, needs: [.aftershock, .aftershockPenetration])),
        (1361, stunner(.offField, [.sameAttribute, .specialty(.attack)], [.aftershock],
                       tier: .t1, needs: [.aftershock, .aftershockPenetration], beside: armorers)),
        (1371, carry(.rupture, .onField, stunOrSupport + [.specialty(.defense)], tier: .t0_5,
                     needs: [.etherDamage, .decibels, .quickAssist], titled: true)),
        (1381, carry(.aftershock, .onField, stunOrSupport, tier: .t1, supplies: [.aftershock],
                     needs: [.aftershock])),
        (1391, stunner(.offField, attackOrRupture, [.crit], joined: [.decibels], tier: .t0, beside: armorers)),
        (1401, carry(.anomaly, .onField, [.specialty(.anomaly), .specialty(.support)], tier: .t0_5,
                     supplies: [.disorder], sameAttributeDisorder: true)),
        (1411, support(anomalyOrFaction, [.attack, .quickAssist, .damage], joined: [.anomalyBuildup, .anomalyDamage],
                       tier: .t0)),
        (1421, support([.sameFaction, .specialty(.rupture)], [.sheerForce, .quickAssist, .healing],
                       tier: .t1_5, role: .defense, time: .quickSwap)),
        (1431, carry(.attack, .onField, [.specialty(.support), .specialty(.defense)], tier: .t0, needs: [.decibels],
                     requires: [.etherVeil], titled: true)),
        (1441, carry(.rupture, .onField, stunOrSupport, tier: .t1_5, needs: [.fireDamage, .healing])),
        (1451, support([.specialty(.rupture), .specialty(.stun)], [.health, .sheerForce, .crit, .quickAssist, .etherVeil],
                       tier: .t0_5)),
        (1461, carry(.attack, .quickSwap, [.specialty(.attack)], tier: .t0_5, supplies: [.attack, .crit],
                     joined: [.energy], needs: [.energy])),
        (1471, carry(.rupture, .onField, stunOrSupport, tier: .t0_5, needs: [.fireDamage, .decibels])),
        (1481, stunner(.quickSwap, attackOrRupture, [.decibels], joined: [.damage], tier: .t0)),
        (1491, support([.specialty(.attack), .sameFaction], [.attack, .quickAssist, .etherVeil, .catsGaze],
                       joined: [.stunWindow], tier: .t0)),
        (1501, carry(.anomaly, .onField, stunOrSupport + anomalyOrFaction, tier: .t0_5, supplies: [.disorder], needs: [.etherDamage, .etherVeil])),
        (1511, stunner(.quickSwap, anomalyOrFaction, joined: [.anomalyBuildup, .disorder], tier: .t0, needs: [.disorder])),
        (1521, carry(.attack, .quickSwap, [.specialty(.stun), .sameAttribute], tier: .t0_5, supplies: [.electricDefenseIgnore],
                     joined: [.crit], needs: [.energy])),
        (1531, carry(.rupture, .onField, stunOrSupport + [.specialty(.defense)], tier: .t0_5, needs: [.decibels])),
        (1541, carry(.anomaly, .quickSwap, [.specialty(.anomaly), .specialty(.support)],
                     tier: .t0_5, supplies: [.disorder, .frostbite], needs: [.iceDamage])),
        (1551, carry(.attack, .onField, stunOrSupport, tier: .t0_5, needs: [.etherDamage, .decibels])),
        (1561, carry(.anomaly, .quickSwap, [.specialty(.anomaly), .sameAttribute], tier: .t0,
                     supplies: [.anomalyBuildup, .vortex], needs: [.vortex, .energy])),
        (1571, stunner(.quickSwap, attackOrRupture + [.sameFaction], [.quickAssist], joined: [.damage],
                       tier: .t0, needs: [.sheerForce], beside: armorers)),
        (1581, carry(.anomaly, .offField, anomalyOrFaction, role: .subCarry, tier: .t0, supplies: [.refringe],
                     joined: [.attack, .anomalyBuildup])),
        (1591, carry(.attack, .onField, stunOrSupport, tier: .t0, needs: [.iceDamage])),
        (1601, carry(.armorer, .onField, [.specialty(.stun), .specialty(.defense), .specialty(.armorer)],
                     tier: .t0, joined: [.laceration], needs: [.fireDamage], titled: true)),
        (1611, carry(.armorer, .onField, [.specialty(.stun), .specialty(.armorer), .sameAttribute],
                     tier: .t0, joined: [.laceration])),
        (1621, stunner(.quickSwap, attackOrRupture + [.specialty(.armorer)], [.crit, .laceration],
                       joined: [.windDamage], tier: .t0, needs: [.energy])),
        (1631, carry(.attack, .onField, stunOrSupport + [.sameFaction], tier: .t0)),
        (1641, carry(.anomaly, .quickSwap, anomalyOrFaction, tier: .t0, supplies: [.disorder, .anomalyCrit],
                     needs: [.fireDamage])),
        (1651, carry(.anomaly, .quickSwap, [], tier: .standard, assist: nil, needs: [.energy])),
        (1661, support([.specialty(.armorer), .specialty(.stun)], [.defense, .shield, .damage, .quickAssist],
                       tier: .t0, role: .defense)),
    ]

    private static func carry(_ archetype: AgentCombatProfile.Archetype, _ time: AgentCombatProfile.FieldTime,
                              _ join: [AgentCombatProfile.JoinCondition], role: AgentCombatProfile.Role = .carry,
                              tier: AgentCombatProfile.Tier, assist: AgentCombatProfile.Assist? = .defensive,
                              supplies: Set<CombatEffect> = [], joined: Set<CombatEffect> = [],
                              needs: Set<CombatEffect> = [], requires: Set<CombatEffect> = [],
                              sameAttributeDisorder: Bool = false, titled: Bool? = nil) -> AgentCombatProfile {
        let shared: Set<CombatEffect> = archetype == .aftershock ? [.damage, .aftershockPenetration] : [.damage]
        let scaling: Set<CombatEffect> = switch archetype.family {
        case .anomaly: [.attack, .catsGaze, .anomalyCrit, .anomalyDamage, .anomalyProficiency, .anomalyBuildup,
                        .defenseReduction, .penetration, .disorder, .refringe]
        case .armorer: [.defense, .crit, .laceration, .stunWindow, .daze]
        case .rupture: [.health, .sheerForce, .crit, .stunWindow, .daze]
        default: [.attack, .crit, .catsGaze, .defenseReduction, .penetration, .stunWindow, .daze]
        }
        return AgentCombatProfile(role: role, archetype: archetype, fieldTime: time, join: join, assist: assist,
                                  supplies: supplies, joinedSupplies: joined, needs: shared.union(scaling).union(needs),
                                  requires: requires, canDisorderSameAttribute: sameAttributeDisorder,
                                  metaTier: tier, titledCarry: titled)
    }

    private static func stunner(_ time: AgentCombatProfile.FieldTime, _ join: [AgentCombatProfile.JoinCondition],
                                _ supplies: Set<CombatEffect> = [], joined: Set<CombatEffect> = [], tier: AgentCombatProfile.Tier,
                                needs: Set<CombatEffect> = [],
                                beside: [AgentCombatProfile.JoinCondition] = []) -> AgentCombatProfile {
        AgentCombatProfile(role: .stunner, fieldTime: time, join: join, playsWithoutJoin: beside, assist: .defensive,
                           supplies: supplies.union([.stunWindow, .daze]), joinedSupplies: joined,
                           needs: needs, metaTier: tier)
    }

    private static func support(_ join: [AgentCombatProfile.JoinCondition], _ supplies: Set<CombatEffect>,
                                joined: Set<CombatEffect> = [], tier: AgentCombatProfile.Tier,
                                assist: AgentCombatProfile.Assist = .defensive, role: AgentCombatProfile.Role = .support,
                                time: AgentCombatProfile.FieldTime = .offField,
                                beside: [AgentCombatProfile.JoinCondition] = []) -> AgentCombatProfile {
        AgentCombatProfile(role: role, fieldTime: time, join: join, playsWithoutJoin: beside, assist: assist,
                           supplies: supplies, joinedSupplies: joined, metaTier: tier)
    }
}
