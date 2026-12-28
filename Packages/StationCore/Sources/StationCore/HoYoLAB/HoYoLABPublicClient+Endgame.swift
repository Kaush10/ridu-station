import Foundation

extension HoYoLABPublicClient {
    public enum Schedule: String, Sendable {
        case current = "1"
        case previous = "2"
    }

    public func shiyuCycle(for role: GameRole, schedule: Schedule = .current) async throws(HoYoLABError) -> ShiyuCycle? {
        let query = [URLQueryItem(name: "schedule_type", value: schedule.rawValue)]
        let wire = try await transport.read(.shiyu, role: role, extra: query).payload(WireShiyu.self)
        switch (wire.hadalVer, wire.hadalInfoV1, wire.hadalInfoV2) {
        case ("v1", let info?, _): return try info.cycle(in: role.region)
        case ("v2", _, let info?): return try info.cycle(in: role.region)
        case ("v1", nil, _), ("v2", _, nil): return nil
        default: throw .decodeError
        }
    }

    public func assaultCycle(for role: GameRole, schedule: Schedule = .current) async throws(HoYoLABError) -> AssaultCycle? {
        let query = [URLQueryItem(name: "schedule_type", value: schedule.rawValue)]
        let wire = try await transport.read(.assault, role: role, extra: query).payload(WireAssault.self)
        return wire.cycle(in: role.region)
    }
}

private struct WireServerTime: Decodable {
    let year: Int
    let month: Int
    let day: Int
    let hour: Int
    let minute: Int
    let second: Int

    /// Nil for a time that doesn't exist or that the archive can't save.
    func date(in region: ServerRegion) -> Date? {
        EventTime.WallClock(year: year, month: month, day: day, hour: hour, minute: minute, second: second)
            .map { $0.instant(atUTCOffset: region.utcOffsetSeconds) }
            .flatMap { GameClock.supportedInstants.contains($0) ? $0 : nil }
    }
}

private func wireURL(_ string: String?) -> URL? {
    guard let string, !string.isEmpty else { return nil }
    return URL(string: string)
}

private func wireRating(_ string: String?) throws(HoYoLABError) -> ShiyuCycle.Rating? {
    guard let string, !string.isEmpty else { return nil }
    guard let rating = ShiyuCycle.Rating(rawValue: string) else { throw .decodeError }
    return rating
}

private struct WireEndgameBuff: Decodable, Hashable {
    let name: String
    let text: String
    let icon: URL?

    private enum CodingKeys: String, CodingKey {
        case name, title, desc, text, description, icon
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try [CodingKeys.name, .title].compactMap { try container.decodeIfPresent(String.self, forKey: $0) }
            .first { !$0.isEmpty } ?? ""
        text = try [CodingKeys.desc, .text, .description].compactMap {
            try container.decodeIfPresent(String.self, forKey: $0)
        }.first { !$0.isEmpty } ?? ""
        icon = wireURL(try container.decodeIfPresent(String.self, forKey: .icon))
    }

    var shiyu: ShiyuCycle.Buff { .init(name: name, text: text, icon: icon) }
    var assault: AssaultCycle.Buff { .init(name: name, text: text, icon: icon) }
}

private struct WireEndgameBuffs: Decodable {
    let values: [WireEndgameBuff]

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let array = try? container.decode([WireEndgameBuff].self) {
            values = array
        } else {
            values = [try container.decode(WireEndgameBuff.self)]
        }
    }

    static func merging(_ buffer: Self?, _ buffs: Self?) -> [WireEndgameBuff] {
        uniqueEndgameValues(((buffer?.values ?? []) + (buffs?.values ?? [])).filter {
            !$0.name.isEmpty || !$0.text.isEmpty || $0.icon != nil
        })
    }
}

private struct WireTeam: Decodable {
    struct Agent: Decodable {
        let id: Int
        let level: Int
        let elementType: Int?
        let rarity: String?
        let rank: Int?
        let roleSquareUrl: String?
    }

    struct Buddy: Decodable {
        let id: Int
        let level: Int?
        let rarity: String?
        let bangbooRectangleUrl: String?
    }

    let avatarList: [Agent]?
    let buddy: Buddy?

    var team: EndgameTeam? {
        let agents = (avatarList ?? []).map { agent in
            EndgameAgent(id: AgentID(agent.id), level: agent.level, rarity: agent.rarity.flatMap(Rarity.init(rawValue:)),
                         attribute: agent.elementType.flatMap { HoYoLABGameCodes.attributes[$0] },
                         mindscape: agent.rank ?? 0, icon: wireURL(agent.roleSquareUrl))
        }
        let bangboo = buddy.map { buddy in
            EndgameBangboo(id: buddy.id, level: buddy.level, rarity: buddy.rarity.flatMap(Rarity.init(rawValue:)),
                           icon: wireURL(buddy.bangbooRectangleUrl))
        }
        guard !agents.isEmpty || bangboo != nil else { return nil }
        return EndgameTeam(agents: agents, bangboo: bangboo)
    }
}

private struct WireShiyu: Decodable {
    struct V1: Decodable {
        struct Floor: Decodable {
            struct Node: Decodable {
                let avatarList: [WireTeam.Agent]?
                let buddy: WireTeam.Buddy?
                let battleTime: Int?

                var node: ShiyuCycle.Node? {
                    WireTeam(avatarList: avatarList, buddy: buddy).team.map { team in
                        ShiyuCycle.Node(score: nil, clearSeconds: battleTime.flatMap { $0 > 0 ? $0 : nil }, team: team)
                    }
                }
            }

            let layerIndex: Int
            let rating: String
            let floorChallengeTime: WireServerTime?
            let node1: Node?
            let node2: Node?
        }

        let scheduleId: Int
        let hadalBeginTime: WireServerTime?
        let hadalEndTime: WireServerTime?
        let hasData: Bool
        let maxLayer: Int
        let allFloorDetail: [Floor]?
        let fastLayerTime: Int?

        func cycle(in region: ServerRegion) throws(HoYoLABError) -> ShiyuCycle? {
            guard let opens = hadalBeginTime?.date(in: region), let closes = hadalEndTime?.date(in: region),
                  opens < closes else {
                return nil
            }
            let floors = allFloorDetail ?? []
            let deepest = floors.max { $0.layerIndex < $1.layerIndex }
            let outcome: ShiyuCycle.Outcome
            if hasData, let deepest {
                guard let rating = try wireRating(deepest.rating) else { throw .decodeError }
                outcome = .cleared(rating: rating, frontier: maxLayer, score: nil)
            } else {
                outcome = .notAttempted
            }
            var frontiers: [ShiyuCycle.Frontier] = []
            for floor in floors.sorted(by: { $0.layerIndex < $1.layerIndex }) {
                frontiers.append(ShiyuCycle.Frontier(number: floor.layerIndex,
                                                     isCritical: floor.layerIndex == ShiyuCycle.frontierCount,
                                                     rating: try wireRating(floor.rating),
                                                     clearedAt: floor.floorChallengeTime?.date(in: region),
                                                     nodes: [floor.node1, floor.node2].compactMap { $0?.node }))
            }
            return ShiyuCycle(id: scheduleId, opens: opens, closes: closes, outcome: outcome,
                              clearSeconds: hasData ? fastLayerTime.flatMap { $0 > 0 ? $0 : nil } : nil,
                              frontiers: frontiers)
        }
    }

    struct V2: Decodable {
        struct Brief: Decodable {
            let curPeriodZoneLayerCount: Int
            let score: Int
            let rating: String
            let rankPercent: Int?
            let battleTime: Int?
            let maxScore: Int?
            let challengeTime: WireServerTime?
        }

        struct Layer: Decodable {
            enum Side {
                case played(ShiyuCycle.Node)
                case preClear(ShiyuCycle.PreClearNode)
            }

            struct MonsterInfo: Decodable {
                struct Monster: Decodable {
                    let id: Int
                    let name: String
                    let level: Int?
                    let physicsWeakness: Int?
                    let fireWeakness: Int?
                    let iceWeakness: Int?
                    let elecWeakness: Int?
                    let etherWeakness: Int?

                    func monster(level fallback: Int?) -> ShiyuCycle.Monster {
                        let values: [Attribute: Int?] = [
                            .physical: physicsWeakness, .fire: fireWeakness, .ice: iceWeakness,
                            .electric: elecWeakness, .ether: etherWeakness,
                        ]
                        return .init(id: id, name: name, level: level ?? fallback, affinities: values.compactMapValues {
                            $0.flatMap(ElementalAffinity.init(rawValue:))
                        })
                    }
                }

                let level: Int?
                let list: [Monster]?

                private enum CodingKeys: String, CodingKey { case level, list }

                init(from decoder: any Decoder) throws {
                    if let monsters = try? decoder.singleValueContainer().decode([Monster].self) {
                        level = nil
                        list = monsters
                    } else {
                        let container = try decoder.container(keyedBy: CodingKeys.self)
                        level = try container.decodeIfPresent(Int.self, forKey: .level)
                        list = try container.decodeIfPresent([Monster].self, forKey: .list)
                    }
                }
            }

            let layerId: Int?
            let battleTime: Int?
            let score: Int?
            let maxScore: Int?
            let avatarList: [WireTeam.Agent]?
            let buddy: WireTeam.Buddy?
            let buffer: WireEndgameBuffs?
            let buffs: WireEndgameBuffs?
            let monsterInfo: MonsterInfo?

            var side: Side? {
                let buffs = WireEndgameBuffs.merging(buffer, self.buffs).map(\.shiyu)
                let monsters = (monsterInfo?.list ?? []).map { $0.monster(level: monsterInfo?.level) }
                let clearSeconds = battleTime.flatMap { $0 > 0 ? $0 : nil }
                let maxScore = self.maxScore.flatMap { $0 > 0 ? $0 : nil }
                if let team = WireTeam(avatarList: avatarList, buddy: buddy).team {
                    return .played(.init(score: score, clearSeconds: clearSeconds, team: team, maxScore: maxScore,
                                         buffs: buffs, monsters: monsters))
                }
                guard maxScore != nil || !buffs.isEmpty || !monsters.isEmpty else { return nil }
                return .preClear(.init(layerID: layerId, maxScore: maxScore, buffs: buffs, monsters: monsters))
            }
        }

        struct Detail: Decodable {
            let rating: String?
            let challengeTime: WireServerTime?
            let layerChallengeInfoList: [Layer]?
            let buffer: WireEndgameBuffs?
            let buffs: WireEndgameBuffs?

            func frontier(number: Int, isCritical: Bool, rating fallback: ShiyuCycle.Rating?, clearedAt: Date?,
                          in region: ServerRegion) throws(HoYoLABError) -> ShiyuCycle.Frontier? {
                let layers = (layerChallengeInfoList ?? []).sorted { ($0.layerId ?? 0) < ($1.layerId ?? 0) }
                let rating = try wireRating(rating) ?? fallback
                var nodes: [ShiyuCycle.Node] = []
                var preClearNodes: [ShiyuCycle.PreClearNode] = []
                var buffs = WireEndgameBuffs.merging(buffer, self.buffs).map(\.shiyu)
                for side in layers.compactMap(\.side) {
                    switch side {
                    case .played(let node):
                        nodes.append(node)
                        buffs += node.buffs
                    case .preClear(let node):
                        preClearNodes.append(node)
                        buffs += node.buffs
                    }
                }
                guard rating != nil || !nodes.isEmpty || !preClearNodes.isEmpty || !buffs.isEmpty else { return nil }
                return ShiyuCycle.Frontier(number: number, isCritical: isCritical, rating: rating,
                                           clearedAt: challengeTime?.date(in: region) ?? clearedAt, nodes: nodes,
                                           buffs: uniqueEndgameValues(buffs), preClearNodes: preClearNodes)
            }
        }

        let zoneId: Int
        let hadalBeginTime: WireServerTime?
        let hadalEndTime: WireServerTime?
        let brief: Brief?
        let fourthLayerDetail: Detail?
        let fitfhLayerDetail: Detail?

        func cycle(in region: ServerRegion) throws(HoYoLABError) -> ShiyuCycle? {
            guard let opens = hadalBeginTime?.date(in: region), let closes = hadalEndTime?.date(in: region),
                  opens < closes else {
                return nil
            }
            let rating = try wireRating(brief?.rating)
            let outcome: ShiyuCycle.Outcome
            switch (brief, rating) {
            case (let brief?, let rating?):
                outcome = .cleared(rating: rating, frontier: brief.curPeriodZoneLayerCount, score: brief.score)
            case (let brief?, nil) where brief.curPeriodZoneLayerCount > 0:
                outcome = .reached(frontier: brief.curPeriodZoneLayerCount)
            default:
                outcome = .notAttempted
            }
            let briefTime = brief?.challengeTime?.date(in: region)
            let frontiers = [
                try fourthLayerDetail?.frontier(number: 4, isCritical: false, rating: nil, clearedAt: nil, in: region),
                try fitfhLayerDetail?.frontier(number: 5, isCritical: true, rating: rating, clearedAt: briefTime,
                                               in: region),
            ].compactMap { $0 }
            return ShiyuCycle(id: zoneId, opens: opens, closes: closes, outcome: outcome,
                              maxScore: brief?.maxScore.flatMap { $0 > 0 ? $0 : nil },
                              topRankBasisPoints: brief?.rankPercent.flatMap { $0 > 0 ? $0 : nil },
                              clearSeconds: brief?.battleTime.flatMap { $0 > 0 ? $0 : nil },
                              frontiers: frontiers)
        }
    }

    let hadalVer: String
    let hadalInfoV1: V1?
    let hadalInfoV2: V2?
}

private struct WireAssault: Decodable {
    struct Run: Decodable {
        struct Boss: Decodable {
            let name: String
            let icon: String?
            let bgIcon: String?
            let raceIcon: String?
        }

        let score: Int
        let star: Int
        let maxScore: Int?
        let boss: [Boss]
        let buffer: WireEndgameBuffs?
        let buffs: WireEndgameBuffs?
        let avatarList: [WireTeam.Agent]?
        let buddy: WireTeam.Buddy?
        let challengeTime: WireServerTime?

        func run(in region: ServerRegion) -> AssaultCycle.Run {
            let art = (boss.map(\.bgIcon) + boss.map(\.icon) + boss.map(\.raceIcon)).compactMap(wireURL)
            return AssaultCycle.Run(boss: boss.first?.name ?? "", stars: star, score: score,
                                    bossIcon: wireURL(boss.first?.icon), bossArt: wireURL(boss.first?.bgIcon),
                                    buffs: WireEndgameBuffs.merging(buffer, buffs).map(\.assault),
                                    team: WireTeam(avatarList: avatarList, buddy: buddy).team,
                                    challengedAt: challengeTime?.date(in: region), maxScore: maxScore,
                                    bossArtCandidates: art)
        }
    }

    let zoneId: Int
    let startTime: WireServerTime?
    let endTime: WireServerTime?
    let totalScore: Int?
    let totalStar: Int?
    let totalMaxScore: Int?
    let roomMaxScore: Int?
    let rankPercent: Int?
    let list: [Run]?
    let hasHard: Bool?
    let hardList: [Run]?
    let hardRankPercent: Int?

    func cycle(in region: ServerRegion) -> AssaultCycle? {
        guard let opens = startTime?.date(in: region), let closes = endTime?.date(in: region),
              opens < closes else { return nil }
        return AssaultCycle(id: zoneId, opens: opens, closes: closes, stars: totalStar ?? 0, score: totalScore ?? 0,
                            runs: (list ?? []).map { $0.run(in: region) },
                            topRankBasisPoints: rankPercent.flatMap { $0 > 0 ? $0 : nil },
                            rankPercent: rankPercent.map { Double($0) / 100 },
                            totalMaxScore: totalMaxScore, roomMaxScore: roomMaxScore, hasHard: hasHard ?? false,
                            hardChallenges: (hardList ?? []).map { $0.run(in: region) },
                            hardRankPercent: hardRankPercent.map { Double($0) / 100 })
    }
}
