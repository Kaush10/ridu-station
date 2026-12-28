import Foundation

extension HoYoLABPublicClient {
    public func agents(for role: GameRole) async throws(HoYoLABError) -> [HoYoLABAgentSummary] {
        let agents = try await transport.read(.agents, role: role).payload(WireAgents.self).avatarList
        var seen = Set<Int>()
        guard agents.allSatisfy({ seen.insert($0.id).inserted }) else { throw .decodeError }
        return agents.map { agent in
            HoYoLABAgentSummary(id: AgentID(agent.id), name: agent.name, level: agent.level, mindscape: agent.rank,
                                rarity: Rarity.known(agent.rarity),
                                attribute: HoYoLABGameCodes.attributes[agent.elementType],
                                specialty: HoYoLABGameCodes.specialties[agent.avatarProfession],
                                portraitURL: agent.roleSquareURL.flatMap(CompanionURL.https))
        }
    }

    public func bangboos(for role: GameRole) async throws(HoYoLABError) -> [HoYoLABBangboo] {
        try await transport.read(.bangboos, role: role).payload(WireBangboos.self).list.map { bangboo in
            HoYoLABBangboo(id: bangboo.id, name: bangboo.name, rarity: Rarity.known(bangboo.rarity),
                           level: bangboo.level, rank: bangboo.star)
        }
    }

    public func accountStats(for role: GameRole) async throws(HoYoLABError) -> HoYoLABAccountStats {
        let index = try await transport.read(.index, role: role).payload(WireIndex.self)
        let stats = index.stats
        return HoYoLABAccountStats(activeDays: stats.activeDays, agentsOwned: stats.avatarNum, bangboosOwned: stats.buddyNum,
                                   achievements: stats.achievementCount, shiyuFrontiers: stats.curPeriodZoneLayerCount,
                                   reputation: stats.worldLevelName, avatarURL: index.curHeadIconURL.flatMap(CompanionURL.https))
    }
}

private struct WireAgents: Decodable {
    struct Agent: Decodable {
        // convertFromSnakeCase capitalizes after digits, so "name_mi18n" arrives as "nameMi18N".
        private enum CodingKeys: String, CodingKey {
            case id, level, elementType, avatarProfession, rarity, rank
            case name = "nameMi18N"
            case roleSquareURL = "roleSquareUrl"
        }

        let id: Int
        let level: Int
        let name: String
        let elementType: Int
        let avatarProfession: Int
        let rarity: String
        let rank: Int
        let roleSquareURL: String?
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
    private enum CodingKeys: String, CodingKey {
        case stats
        case curHeadIconURL = "curHeadIconUrl"
    }

    struct Stats: Decodable {
        let activeDays: Int
        let avatarNum: Int
        let buddyNum: Int
        let achievementCount: Int
        let curPeriodZoneLayerCount: Int
        let worldLevelName: String
    }

    let stats: Stats
    let curHeadIconURL: String?
}
