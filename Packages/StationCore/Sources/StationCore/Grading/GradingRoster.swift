import Foundation

enum GradingAgent: Int, CaseIterable {
    case anby = 1011, nekomata = 1021, nicole = 1031, soldier11 = 1041, yidhari = 1051, corin = 1061
    case caesar = 1071, billy = 1081, miyabi = 1091, koleda = 1101, anton = 1111, ben = 1121
    case soukaku = 1131, lycaon = 1141, lucy = 1151, lighter = 1161, burnice = 1171, grace = 1181
    case ellen = 1191, harumasa = 1201, rina = 1211, yanagi = 1221, zhuYuan = 1241, qingyi = 1251
    case ratThiren = 1261, seth = 1271, piper = 1281, hugo = 1291, orphieAndMagus = 1301, astraYao = 1311
    case evelyn = 1321, vivian = 1331, zhao = 1341, pulchra = 1351, trigger = 1361, yixuan = 1371
    case soldier0Anby = 1381, juFufu = 1391, alice = 1401, yuzuha = 1411, panYinhu = 1421
    case yeShunguang = 1431, manato = 1441, lucia = 1451, seed = 1461, banyue = 1471, dialyn = 1481
    case sunna = 1491, aria = 1501, nangongYu = 1511, cissia = 1521, starlightBilly = 1531
    case promeia = 1541, pyrois = 1551, velina = 1561, norma = 1571, remielle = 1581, sigrid = 1591
    case sunbringer = 1601, claret = 1611, roxy = 1621, severian = 1631, phoenix = 1641, kafka = 1651
    case robin = 1661

    var id: AgentID { AgentID(rawValue) }
}

enum GradingRoster {
    static let recipes: [GradingAgent: GradingRecipe] = [
        .anby: .stun([.electricDMG]).fourPiece(31200, 33200),
        .nekomata: .critDPS([.physicalDMG]).fourPiece(32600, 31000),
        .nicole: .support(GradingWeights.proficiencySupport, scaling: .atkPercent)
            .mains(.four, optimal: [.anomalyProficiency], allowed: [.atkPercent, .critRate])
            .optimal(.five, .penRatio).allowing(.five, .etherDMG)
            .optimal(.six, .energyRegenPercent, .anomalyMasteryPercent)
            .highlighting(.anomalyMastery, .energyRegen, .anomalyProficiency)
            .requires(.anomalyMastery, 117, "Fast Ether Anomaly buildup target")
            .requires(.energyRegen, 2.6, "Sustains EX Special DEF-shred uptime")
            .fourPiece(33400, 31600),
        .soldier11: .critDPS([.fireDMG]).fourPiece(32200, 31000),
        .yidhari: .rupture([.iceDMG]).fourPiece(33100),
        .corin: .critDPS([.physicalDMG]).fourPiece(32600, 31000),
        .caesar: .defense(GradingWeights.stun, scaling: .atkPercent, [.physicalDMG])
            .mains(.six, optimal: [.impactPercent], allowed: [.energyRegenPercent, .atkPercent])
            .highlighting(.impact)
            .requires(.impact, 165, "Strong Aegis Shield and stun Impact target")
            .fourPiece(31900, 31200),
        .billy: .critDPS([.physicalDMG]).fourPiece(31000, 32600),
        .miyabi: .critDPS([.iceDMG]).weighting([.critDMG: 0.9, .anomalyProficiency: 0.6])
            .highlighting(.critRate, .critDMG, .anomalyProficiency, .atk)
            .allowing(.four, .anomalyProficiency).allowing(.six, .anomalyMasteryPercent).fourPiece(32700)
            .requires(.critRate, 80, "Maxes Frost buildup bonus against Icefire"),
        .koleda: .stun([.fireDMG]).fourPiece(31200, 33200),
        .anton: .critDPS([.electricDMG]).fourPiece(32400, 31000),
        .ben: .defense(GradingWeights.defScaling, scaling: .defPercent, [.fireDMG])
            .highlighting(.def, .critRate, .critDMG)
            .requires(.def, 2200, "Strong DEF-to-ATK and shield threshold")
            .fourPiece(31900, 31600),
        .soukaku: .support(GradingWeights.atkScaling, scaling: .atkPercent)
            .requires(.atk, 2500, "Maxes team ATK buff", aboveTargetCredit: 0.25)
            .fourPiece(32800, 31600),
        .lycaon: .stun([.iceDMG]).fourPiece(31200, 33200),
        .lucy: .support(GradingWeights.atkScaling, scaling: .atkPercent).fourPiece(32800, 31600)
            .requires(.atk, 2266, "Maxes Lv. 12 Cheer On! ATK buff"),
        .lighter: .stun([.fireDMG]).fourPiece(31200, 33200)
            .requires(.impact, 225, "Maxes Elation with full Morale and Core F"),
        .burnice: .anomaly([.fireDMG]).optimal(.six, .energyRegenPercent).fourPiece(31800)
            .highlighting(.anomalyProficiency, .atk, .energyRegen)
            .requires(.anomalyProficiency, 300, "Maxes Afterburn's AP bonus"),
        .grace: .anomaly([.electricDMG]).fourPiece(31300, 32400),
        .ellen: .critDPS([.iceDMG]).weighting([.critDMG: 0.8]).fourPiece(32500, 31000),
        .harumasa: .critDPS([.electricDMG]).weighting([.critDMG: 0.9]).fourPiece(32400, 32900),
        .rina: .support(GradingWeights.proficiencySupport, scaling: .atkPercent)
            .mains(.five, optimal: [.penRatio], allowed: [.atkPercent])
            .allowing(.four, .anomalyProficiency).highlighting(.penRatio, .energyRegen)
            .requires(.penRatio, 72, "Maxes team PEN Ratio buff")
            .fourPiece(33400, 31600),
        .yanagi: .anomaly([.electricDMG]).fourPiece(31800, 32400),
        .zhuYuan: .critDPS([.etherDMG]).weighting([.critRate: 0.8]).fourPiece(32300, 31000),
        .qingyi: .stun([.electricDMG]).fourPiece(31200, 33200)
            .requires(.impact, 220, "Maxes Impact-to-ATK conversion"),
        .ratThiren: .anomaly([.physicalDMG]).fourPiece(32600, 31300)
            .requires(.anomalyProficiency, 375, "Guarantees Gnawed Assault crits")
            .requires(.anomalyProficiency, 420, "Maxes Passion ATK bonus"),
        .seth: .defense(GradingWeights.atkShield, scaling: .atkPercent, [.electricDMG])
            .allowing(.four, .anomalyProficiency).allowing(.six, .anomalyMasteryPercent).fourPiece(31600, 31900)
            .requires(.atk, 3750, "Maxes Shield of Firm Resolve"),
        .piper: .anomaly([.physicalDMG]).fourPiece(32600, 31300),
        .hugo: .critDPS([.iceDMG]).weighting([.critDMG: 0.9]).fourPiece(31400, 31000),
        .orphieAndMagus: .critDPS([.fireDMG]).weighting([.critRate: 0.85])
            .optimal(.six, .energyRegenPercent).highlighting(.energyRegen, .critRate, .critDMG, .atk)
            .fourPiece(32900, 32800)
            .requires(.energyRegen, 3.7, "Maxes Zeroed In team ATK buff"),
        .astraYao: .support(GradingWeights.atkScaling, scaling: .atkPercent)
            .requires(.atk, 3429, "Maxes team ATK buff", aboveTargetCredit: 0.25)
            .fourPiece(32800, 33400),
        .evelyn: .critDPS([.fireDMG]).weighting([.critRate: 0.85])
            .fourPiece(32800, 31000)
            .requires(.critRate, 55, "Unlocks Chain and Ultimate bonus with Core F Binding Seal"),
        .vivian: .anomaly([.etherDMG]).weighting([.atkPercent: 0.55, .flatATK: 0.18])
            .highlighting(.anomalyProficiency, .anomalyMastery, .atk)
            .fourPiece(33000)
            .requires(.anomalyProficiency, 400, "Strong Abloom Disorder scaling target"),
        .zhao: .defense(GradingWeights.hpScaling, scaling: .hpPercent, [.iceDMG])
            .weighting([.critRate: 0.2, .critDMG: 0.4]).highlighting(.hp, .critDMG)
            .fourPiece(32800, 31900)
            .requires(.hp, 27_000, "Maxes squad DMG bonus in Ether Veil"),
        .pulchra: .stun([.physicalDMG]).fourPiece(31200, 33200),
        .trigger: .stun([.electricDMG]).weighting([.critRate: 1]).highlighting(.critRate, .impact)
            .fourPiece(31200, 33200).requires(.critRate, 90, "Maxes Aftershock Daze bonus"),
        .yixuan: .rupture([.etherDMG]).fourPiece(33100)
            .requires(.hp, 18_000, "Endgame HP-to-Sheer Force target"),
        .soldier0Anby: .critDPS([.electricDMG]).fourPiece(32900, 31000),
        .juFufu: .stun([.fireDMG]).weighting([.atkPercent: 1, .flatATK: 0.33])
            .optimal(.four, .atkPercent).optimal(.six, .atkPercent).highlighting(.atk, .impact)
            .fourPiece(33200, 31200).requires(.atk, 3400, "Maxes Tiger's Roar CRIT DMG buff"),
        .alice: .anomaly([.physicalDMG]).highlighting(.anomalyMastery, .anomalyProficiency, .atk)
            .fourPiece(32600, 31300)
            .requires(.anomalyMastery, 140, "Starts converting extra AM into AP"),
        .yuzuha: .support(GradingWeights.atkScaling, scaling: .atkPercent).allowing(.four, .anomalyProficiency)
            .optimal(.six, .anomalyMasteryPercent).highlighting(.anomalyMastery, .atk, .energyRegen)
            .fourPiece(33400, 32800)
            .requires(.atk, 3000, "Maxes Tanuki Wish ATK buff")
            .requires(.anomalyMastery, 200, "Maxes squad Anomaly and Disorder buffs"),
        .panYinhu: .defense(GradingWeights.atkScaling, scaling: .atkPercent, [.physicalDMG])
            .optimal(.six, .energyRegenPercent).highlighting(.atk, .energyRegen)
            .fourPiece(32800, 31900)
            .requires(.atk, 3000, "Maxes Meridian Flow Sheer Force"),
        .yeShunguang: .critDPS([.physicalDMG]).weighting([.critRate: 0.8]).fourPiece(33500)
            // Prydwen: ATK% > CRIT DMG on 4, PEN = ATK% on 5, and her kit covers CRIT Rate past 50%.
            .mains(.four, optimal: [.atkPercent], allowed: [.critDMG])
            .mains(.five, optimal: [.penRatio, .atkPercent], allowed: [.physicalDMG])
            .cappingCritRate(at: 50),
        .manato: .rupture([.fireDMG]).fourPiece(33100),
        .lucia: .support(GradingWeights.hpScaling, scaling: .hpPercent).optimal(.six, .hpPercent).fourPiece(33400)
            .requires(.hp, 24_000, "Maxes Darkbreaker Sheer Force"),
        .seed: .critDPS([.electricDMG]).weighting([.critDMG: 0.85]).fourPiece(33300, 32400),
        .banyue: .rupture([.fireDMG]).weighting([.critDMG: 0.85]).fourPiece(33100),
        .dialyn: .stun([.physicalDMG]).weighting([.critRate: 1, .critDMG: 0.65])
            .optimal(.six, .energyRegenPercent).highlighting(.critRate, .impact, .energyRegen)
            .fourPiece(33200, 31200).requires(.critRate, 100, "Maxes CRIT-to-Impact conversion"),
        .sunna: .support(GradingWeights.atkScaling, scaling: .atkPercent)
            .fourPiece(33400, 32800)
            .requires(.atk, 3500, "Maxes squad ATK buff"),
        .aria: .anomaly([.etherDMG]).highlighting(.anomalyProficiency, .anomalyMastery, .atk)
            .fourPiece(33600, 33000)
            .requires(.anomalyMastery, 250, "Guarantees Abloom crits at M1", minimumMindscape: 1),
        .nangongYu: .stun([.etherDMG], weights: GradingWeights.anomaly)
            .mains(.four, optimal: [.anomalyProficiency], allowed: [.atkPercent])
            .optimal(.six, .anomalyMasteryPercent).highlighting(.anomalyMastery, .anomalyProficiency, .impact)
            .fourPiece(33200, 31200)
            .requires(.anomalyMastery, 110, "Starts converting extra AM into Impact"),
        .cissia: .critDPS([.electricDMG]).weighting([.critDMG: 0.8]).optimal(.six, .energyRegenPercent)
            .highlighting(.critRate, .critDMG, .energyRegen, .atk)
            .fourPiece(32400, 31000)
            .requires(.energyRegen, 3.68, "Maxes Venom DEF ignore"),
        .starlightBilly: .rupture([.physicalDMG]).fourPiece(33100),
        .promeia: .anomaly([.iceDMG]).highlighting(.anomalyMastery, .anomalyProficiency, .atk)
            .fourPiece(33800, 31300)
            .requires(.anomalyMastery, 150, "Starts scaling AP and Abloom DMG"),
        .pyrois: .critDPS([.etherDMG]).fourPiece(34000, 32300),
        .velina: .anomaly([.windDMG]).optimal(.six, .energyRegenPercent)
            .highlighting(.energyRegen, .anomalyProficiency, .atk)
            .fourPiece(33900)
            .requires(.energyRegen, 2.88, "Maxes DMG and Anomaly Mastery bonuses"),
        .norma: .stun([.fireDMG]).weighting([.critRate: 1, .critDMG: 0.65])
            .optimal(.six, .energyRegenPercent).highlighting(.critRate, .impact, .energyRegen)
            .fourPiece(33200, 31200)
            .requires(.critRate, 100, "Maxes CRIT DMG and Daze bonuses")
            .requires(.sheerForce, 960, "Maxes Sheer Force-to-ATK conversion"),
        .remielle: .anomaly([]).optimal(.six, .atkPercent).fourPiece(34100)
            .requires(.atk, 4000, "Maxes team ATK buff with three Anomaly agents"),
        .sigrid: .critDPS([.iceDMG]).weighting([.critRate: 0.55]).fourPiece(33800, 32500),
        .sunbringer: .armorer([.fireDMG]).fourPiece(34300, 34200)
            .requires(.def, 2500, "Endgame Armorer DEF target"),
        .claret: .armorer([.electricDMG]).mains(.five, optimal: [.penRatio], allowed: [.electricDMG, .defPercent])
            .fourPiece(34200, 34300)
            .requires(.def, 2500, "Maxes DEF-scaling kit bonus")
            .requires(.critRate, 128, "Maxes over-cap CRIT conversion"),
        .roxy: .stun([.windDMG]).weighting([.critRate: 1]).optimal(.six, .energyRegenPercent)
            .highlighting(.energyRegen, .critRate, .impact)
            .fourPiece(33200, 31200)
            .requires(.energyRegen, 1.2, "Starts scaling ATK and Impact"),
        .severian: .critDPS([.windDMG]).fourPiece(33900, 31000)
            .requires(.critRate, 100, "Maxes CRIT-to-ATK conversion"),
        .phoenix: .anomaly([.fireDMG]).highlighting(.anomalyMastery, .anomalyProficiency, .atk)
            .fourPiece(31800, 32200)
            .requires(.anomalyMastery, 255, "Guarantees Sear Anomaly crits"),
        .kafka: .anomaly([.electricDMG]).optimal(.six, .energyRegenPercent)
            .highlighting(.anomalyProficiency, .atk, .energyRegen)
            .fourPiece(31800, 32400),
        .robin: .defense(GradingWeights.hpScaling, scaling: .hpPercent, [.etherDMG])
            .fourPiece(33400, 31900)
            .requires(.hp, 26_000, "Maxes Guardian Aria DEF buff"),
    ]

    static var profiles: [AgentID: AgentBuildProfile] {
        Dictionary(recipes.compactMap { agent, recipe in recipe.profile.map { (agent.id, $0) } },
                   uniquingKeysWith: { _, latest in latest })
    }
}
