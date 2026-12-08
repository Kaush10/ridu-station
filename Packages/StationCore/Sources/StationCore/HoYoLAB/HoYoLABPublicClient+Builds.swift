import Foundation

extension HoYoLABPublicClient {
    public func agentBuild(_ agent: AgentID, for role: GameRole) async throws(HoYoLABError) -> AgentBuild {
        let query = [URLQueryItem(name: "id_list[]", value: String(agent.rawValue))]
        let payload = try await transport.read(.agentDetail, role: role, extra: query).payload(WireAvatarInfo.self)
        guard let wire = payload.avatarList.first(where: { $0.id == agent.rawValue }), let build = wire.build else {
            throw .decodeError
        }
        return build
    }

    /// Reads builds `batchSize` agents per request. Agents HoYoLAB omits or sends in a shape this version can't read
    /// are left out.
    public func agentBuilds(_ agents: [AgentID], for role: GameRole) async throws(HoYoLABError) -> [AgentBuild] {
        var builds: [AgentBuild] = []
        for start in stride(from: 0, to: agents.count, by: Self.batchSize) {
            let batch = agents[start..<min(start + Self.batchSize, agents.count)]
            let query = batch.map { URLQueryItem(name: "id_list[]", value: String($0.rawValue)) }
            let payload = try await transport.read(.agentDetail, role: role, extra: query).payload(WireAvatarInfo.self)
            let wanted = Set(batch)
            builds += payload.avatarList.compactMap(\.build).filter { wanted.contains($0.agentID) }
        }
        return builds
    }

    static let batchSize = 10
}

private struct WireAvatarInfo: Decodable {
    struct Property: Decodable {
        let propertyId: Int
        let base: String
        let level: Int?

        var amount: StatAmount? {
            guard let stat = StatKind(propertyID: propertyId), let value = WireAvatarInfo.number(base) else { return nil }
            return StatAmount(stat, value)
        }

        var substat: DiscSubstat? {
            amount.map { DiscSubstat($0, rolls: level.flatMap { $0 >= 1 ? .exact($0) : nil } ?? .unknown) }
        }
    }

    struct AgentProperty: Decodable {
        let propertyId: Int
        let final: String
    }

    struct Suit: Decodable {
        let suitId: Int
    }

    struct Disc: Decodable {
        let level: Int
        let rarity: String
        let properties: [Property]
        let mainProperties: [Property]
        let equipSuit: Suit
        let equipmentType: Int

        var disc: DriveDisc? {
            guard let slot = DiscSlot(rawValue: equipmentType), let main = mainProperties.first?.amount else { return nil }
            let subs = properties.compactMap(\.substat)
            guard subs.count == properties.count else { return nil }
            return DriveDisc(slot: slot, setID: equipSuit.suitId, rarity: Rarity(rawValue: rarity), level: level,
                             main: main, subs: subs)
        }
    }

    struct Weapon: Decodable {
        let id: Int
        let level: Int
        let star: Int
        let rarity: String

        // W-Engines ascend at levels 10, 20, 30, 40 and 50; HoYoLAB omits the stage, so a level on a
        // breakpoint counts as not yet ascended.
        var engine: EquippedEngine? {
            guard (0...60).contains(level) else { return nil }
            return EquippedEngine(id: id, rarity: Rarity(rawValue: rarity), level: level,
                           modification: min(5, max(0, (level - 1) / 10)), refinement: star)
        }
    }

    struct Skill: Decodable {
        let level: Int
        let skillType: Int
    }

    struct Agent: Decodable {
        let id: Int
        let level: Int
        let rank: Int
        let equip: [Disc]
        let weapon: Weapon?
        let properties: [AgentProperty]
        let skills: [Skill]

        var build: AgentBuild? {
            let levels: [(SkillKind, Int)] = skills.compactMap { skill in
                WireAvatarInfo.skillKinds[skill.skillType].map { ($0, skill.level) }
            }
            let skillLevels = [SkillKind: Int](levels, uniquingKeysWith: { first, _ in first })
            let totals: [(StatKind, Double)] = properties.compactMap { property in
                guard let stat = WireAvatarInfo.agentStats[property.propertyId],
                      let value = WireAvatarInfo.number(property.final) else { return nil }
                return (stat, value)
            }
            let stats = StatSheet(totals, uniquingKeysWith: { first, _ in first })
            return AgentBuild(agentID: AgentID(id), source: .hoyolab, level: level, mindscape: rank, engine: weapon?.engine,
                              discs: equip.compactMap(\.disc), skills: skillLevels, stats: stats)
        }
    }

    // HoYoLAB skill_type codes (genshin.py ZZZSkillType).
    static let skillKinds: [Int: SkillKind] = [0: .basic, 1: .special, 2: .dodge, 3: .chain, 5: .core, 6: .assist]

    // HoYoLAB agent property ids for out-of-combat totals (genshin.py ZZZPropertyType).
    static let agentStats: [Int: StatKind] = [
        1: .hp, 2: .atk, 3: .def, 4: .impact, 5: .critRate, 6: .critDMG, 7: .anomalyMastery, 8: .anomalyProficiency,
        9: .penRatio, 11: .energyRegen, 19: .sheerForce, 232: .pen,
        315: .physicalDMG, 316: .fireDMG, 317: .iceDMG, 318: .electricDMG, 319: .etherDMG, 323: .windDMG,
    ]

    static func number(_ text: String) -> Double? {
        let number = Double(text.replacingOccurrences(of: "%", with: "").replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespaces))
        return number.flatMap { $0.isFinite ? $0 : nil }
    }

    let avatarList: [Agent]
}
