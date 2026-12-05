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
        .anby: .stun([.electricDMG]).fourPiece(31200),
        .nekomata: .critDPS([.physicalDMG]).fourPiece(32600, 31000),
        .nicole: .support(GradingWeights.proficiencySupport, scaling: .atkPercent)
            .optimal(.four, .anomalyProficiency).optimal(.five, .penRatio).allowing(.five, .etherDMG)
            .allowing(.six, .anomalyMasteryPercent).fourPiece(31600, 33400),
        .soldier11: .critDPS([.fireDMG]).fourPiece(32200),
        .yidhari: .rupture([.iceDMG]),
        .corin: .critDPS([.physicalDMG]).fourPiece(32600, 31000),
        .caesar: .defense(GradingWeights.atkScaling, scaling: .atkPercent, [.physicalDMG])
            .optimal(.six, .impactPercent).fourPiece(31900, 31200),
        .billy: .critDPS([.physicalDMG]).fourPiece(31000),
        .miyabi: .critDPS([.iceDMG]).allowing(.six, .anomalyMasteryPercent).fourPiece(32700),
        .koleda: .stun([.fireDMG]).fourPiece(31200, 33200),
        .anton: .critDPS([.electricDMG]).fourPiece(32400),
        .ben: .defense(GradingWeights.defScaling, scaling: .defPercent, [.fireDMG]).fourPiece(31900, 31600),
        .soukaku: .support(GradingWeights.atkScaling, scaling: .atkPercent).breakpoint(.atk, cap: 2500)
            .fourPiece(31600, 32800, 33400),
        .lycaon: .stun([.iceDMG]).fourPiece(31200, 33200),
        .lucy: .support(GradingWeights.atkScaling, scaling: .atkPercent).fourPiece(31600, 32800, 33400),
        .lighter: .stun([.fireDMG]).fourPiece(31200, 33200),
        .burnice: .anomaly([.fireDMG]).optimal(.six, .energyRegenPercent).fourPiece(31800),
        .grace: .anomaly([.electricDMG]).fourPiece(31300, 32400),
        .ellen: .critDPS([.iceDMG]).fourPiece(32500, 31000),
        .harumasa: .critDPS([.electricDMG]).fourPiece(32400),
        .rina: .support(GradingWeights.atkScaling, scaling: .atkPercent).optimal(.five, .penRatio)
            .fourPiece(31600, 31100, 33400),
        .yanagi: .anomaly([.electricDMG]).fourPiece(31800, 32400),
        .zhuYuan: .critDPS([.etherDMG]).fourPiece(32300),
        .qingyi: .stun([.electricDMG]).fourPiece(31200, 33200),
        .ratThiren: .anomaly([.physicalDMG]).fourPiece(32600, 31300),
        .seth: .defense(GradingWeights.atkShield, scaling: .atkPercent, [.electricDMG])
            .allowing(.four, .anomalyProficiency).allowing(.six, .anomalyMasteryPercent).fourPiece(31600, 31900),
        .piper: .anomaly([.physicalDMG]).fourPiece(32600, 31300),
        .hugo: .critDPS([.iceDMG]),
        .orphieAndMagus: .critDPS([.fireDMG]).allowing(.six, .energyRegenPercent),
        .astraYao: .support(GradingWeights.atkScaling, scaling: .atkPercent).breakpoint(.atk, cap: 3429)
            .fourPiece(32800, 31600, 33400),
        .evelyn: .critDPS([.fireDMG]),
        .vivian: .anomaly([.etherDMG]),
        .zhao: .defense(GradingWeights.hpScaling, scaling: .hpPercent, [.iceDMG]),
        .pulchra: .stun([.physicalDMG]).fourPiece(31200, 33200),
        .trigger: .stun([.electricDMG]).fourPiece(31200, 33200),
        .yixuan: .rupture([.etherDMG]).fourPiece(33100),
        .soldier0Anby: .critDPS([.electricDMG]),
        .juFufu: .stun([.fireDMG]).optimal(.four, .atkPercent).optimal(.six, .atkPercent).fourPiece(33200, 31200),
        .alice: .anomaly([.physicalDMG]),
        .yuzuha: .support(GradingWeights.atkScaling, scaling: .atkPercent).allowing(.four, .anomalyProficiency)
            .optimal(.six, .anomalyMasteryPercent).fourPiece(33400, 31600, 32800),
        .panYinhu: .defense(GradingWeights.atkScaling, scaling: .atkPercent, [.physicalDMG])
            .optimal(.six, .energyRegenPercent),
        .yeShunguang: .critDPS([.physicalDMG]),
        .manato: .rupture([.fireDMG]),
        .lucia: .support(GradingWeights.hpScaling, scaling: .hpPercent).optimal(.six, .hpPercent).fourPiece(33400),
        .seed: .critDPS([.electricDMG]),
        .banyue: .rupture([.fireDMG]),
        .dialyn: .stun([.physicalDMG]).optimal(.six, .energyRegenPercent).fourPiece(33200, 31200),
        .sunna: .support(GradingWeights.atkScaling, scaling: .atkPercent),
        .aria: .anomaly([.etherDMG]),
        .nangongYu: .stun([.etherDMG]).weighted(GradingWeights.anomaly)
            .mains(.four, optimal: [.anomalyProficiency], allowed: [.atkPercent])
            .optimal(.six, .anomalyMasteryPercent),
        .cissia: .critDPS([.electricDMG]).allowing(.six, .energyRegenPercent),
        .starlightBilly: .rupture([.physicalDMG]),
        .promeia: .anomaly([.iceDMG]),
        .pyrois: .critDPS([.etherDMG]),
        .velina: .anomaly([]).optimal(.six, .energyRegenPercent),
        .norma: .stun([.fireDMG]).optimal(.six, .energyRegenPercent),
        .remielle: .anomaly([]).optimal(.six, .atkPercent),
        .sigrid: .critDPS([.iceDMG]),
        .sunbringer: .armorer([.fireDMG]),
        .claret: .armorer([.electricDMG]),
        .roxy: .stun([]).optimal(.six, .energyRegenPercent),
        .severian: .critDPS([]),
        .phoenix: .anomaly([.fireDMG]),
        .kafka: .anomaly([.electricDMG]).optimal(.six, .energyRegenPercent),
        .robin: .defense(GradingWeights.hpScaling, scaling: .hpPercent, [.etherDMG]),
    ]

    static var profiles: [AgentID: AgentBuildProfile] {
        Dictionary(recipes.compactMap { agent, recipe in recipe.profile.map { (agent.id, $0) } },
                   uniquingKeysWith: { _, latest in latest })
    }
}
