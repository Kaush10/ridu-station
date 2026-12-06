public struct TeamCombatCatalog: Hashable, Codable, Sendable {
    public let agents: [AgentID: AgentCombatProfile]
    public let bosses: [String: BossMatchupProfile]

    public init(agents: [AgentID: AgentCombatProfile] = [:], bosses: [String: BossMatchupProfile] = [:]) {
        self.agents = agents
        self.bosses = bosses
    }

    private enum CodingKeys: String, CodingKey { case agents, bosses }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(agents: try c.decodeIfPresent([AgentID: AgentCombatProfile].self, forKey: .agents) ?? [:],
                  bosses: try c.decodeIfPresent([String: BossMatchupProfile].self, forKey: .bosses) ?? [:])
    }

    static func bossKey(_ name: String) -> String {
        let key = String(name.lowercased().filter { $0.isLetter || $0.isNumber })
        switch key {
        case "corruptedoverlordpompey": return "notoriouspompey"
        case "twinmarionettes", "notoriousmarionettes": return "notoriousmarionette"
        case "typhondestroyer": return "autonomousassaultunittyphondestroyer"
        case "autonomoustacticalunittyphonslugger": return "typhonslugger"
        case "thesobekandthethrall", "sobekandthethrall", "sobekthethrall", "yeshiyuanthethrall",
             "thrallandsobek", "thethrallandsobek":
            return "thrallsobek"
        default: return key
        }
    }

    func bossIndex() -> [String: BossMatchupProfile] {
        let named = bosses.sorted { $0.key < $1.key }.map { (Self.bossKey($0.key), $0.value) }
        return Dictionary(named, uniquingKeysWith: { _, last in last })
    }
}
