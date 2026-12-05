import Foundation

extension HoYoLABPublicClient {
    public func agents(for role: GameRole) async throws(HoYoLABError) -> [HoYoLABAgentSummary] {
        try await transport.read(.agents, role: role).payload(WireAgents.self).avatarList.map { agent in
            HoYoLABAgentSummary(id: AgentID(agent.id), name: agent.name, level: agent.level, mindscape: agent.rank,
                                rarity: Rarity(rawValue: agent.rarity),
                                attribute: HoYoLABGameCodes.attributes[agent.elementType],
                                specialty: HoYoLABGameCodes.specialties[agent.avatarProfession])
        }
    }

    public func bangboos(for role: GameRole) async throws(HoYoLABError) -> [HoYoLABBangboo] {
        try await transport.read(.bangboos, role: role).payload(WireBangboos.self).list.map { bangboo in
            HoYoLABBangboo(id: bangboo.id, name: bangboo.name, rarity: Rarity(rawValue: bangboo.rarity),
                           level: bangboo.level, rank: bangboo.star)
        }
    }

    public func accountStats(for role: GameRole) async throws(HoYoLABError) -> HoYoLABAccountStats {
        let stats = try await transport.read(.index, role: role).payload(WireIndex.self).stats
        return HoYoLABAccountStats(activeDays: stats.activeDays, agentsOwned: stats.avatarNum, bangboosOwned: stats.buddyNum,
                                   achievements: stats.achievementCount, shiyuFrontiers: stats.curPeriodZoneLayerCount,
                                   reputation: stats.worldLevelName)
    }
}

private struct WireAgents: Decodable {
    struct Agent: Decodable {
        // convertFromSnakeCase capitalizes after digits, so "name_mi18n" arrives as "nameMi18N".
        private enum CodingKeys: String, CodingKey {
            case id, level, elementType, avatarProfession, rarity, rank
            case name = "nameMi18N"
        }

        let id: Int
        let level: Int
        let name: String
        let elementType: Int
        let avatarProfession: Int
        let rarity: String
        let rank: Int
    }

    let avatarList: [Agent]
}

private struct WireBangboos: Decodable {
    struct Bangboo: Decodable {
        let id: Int
        let name: String
        let rarity: String
        let level: Int
        let star: Int
    }

    let list: [Bangboo]
}

private struct WireIndex: Decodable {
    struct Stats: Decodable {
        let activeDays: Int
        let avatarNum: Int
        let buddyNum: Int
        let achievementCount: Int
        let curPeriodZoneLayerCount: Int
        let worldLevelName: String
    }

    let stats: Stats
}
