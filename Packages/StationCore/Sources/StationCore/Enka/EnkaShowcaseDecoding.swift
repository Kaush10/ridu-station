import Foundation

extension EnkaShowcase {
    /// Enka asks for a minute or so between reads. A wild answer would otherwise block the showcase for good, or reach
    /// past the dates the archive can save.
    private static let longestWait = 86_400

    /// Reads an Enka `/api/zzz/uid/<uid>` response.
    public init(response data: Data, uid: GameUID, calculator: StatCalculator, fetchedAt: Date) throws(EnkaError) {
        guard let wire = try? JSONDecoder().decode(WireResponse.self, from: data) else { throw .malformedResponse }
        let profile = wire.playerInfo.socialDetail.profileDetail
        player = Player(uid: uid, nickname: profile.nickname, interKnotLevel: profile.level,
                        signature: wire.playerInfo.socialDetail.desc ?? "",
                        profilePictureID: profile.profileID.nonZero, namecardID: profile.callingCardID.nonZero,
                        mainCharacterID: profile.avatarID.nonZero)
        let avatars = wire.playerInfo.showcaseDetail?.avatarList ?? []
        var builds: [AgentBuild] = []
        var unresolved: [AgentID] = []
        for avatar in avatars {
            if let build = avatar.build(calculator: calculator) {
                builds.append(build)
            } else {
                unresolved.append(AgentID(avatar.id))
            }
        }
        self.builds = builds
        unresolvedAgents = unresolved
        refreshesAt = fetchedAt.addingTimeInterval(TimeInterval(min(max(0, wire.ttl ?? 0), Self.longestWait)))
    }
}

private extension Optional<Int> {
    var nonZero: Int? { self == 0 ? nil : self }
}

private struct WireResponse: Decodable {
    let ttl: Int?
    let playerInfo: WirePlayerInfo

    enum CodingKeys: String, CodingKey { case ttl, playerInfo = "PlayerInfo" }
}

private struct WirePlayerInfo: Decodable {
    let socialDetail: WireSocialDetail
    let showcaseDetail: WireShowcaseDetail?

    enum CodingKeys: String, CodingKey { case socialDetail = "SocialDetail", showcaseDetail = "ShowcaseDetail" }
}

private struct WireSocialDetail: Decodable {
    let profileDetail: WireProfileDetail
    let desc: String?

    enum CodingKeys: String, CodingKey { case profileDetail = "ProfileDetail", desc = "Desc" }
}

private struct WireProfileDetail: Decodable {
    let nickname: String
    let level: Int
    let profileID: Int?
    let callingCardID: Int?
    let avatarID: Int?

    enum CodingKeys: String, CodingKey {
        case nickname = "Nickname", level = "Level", profileID = "ProfileId", callingCardID = "CallingCardId"
        case avatarID = "AvatarId"
    }
}

private struct WireShowcaseDetail: Decodable {
    let avatarList: [WireAvatar]?

    enum CodingKeys: String, CodingKey { case avatarList = "AvatarList" }
}

private struct WireAvatar: Decodable {
    let id: Int
    let level: Int
    let promotionLevel: Int
    let talentLevel: Int
    let coreSkillEnhancement: Int
    let skillLevelList: [WireSkill]?
    let weapon: WireWeapon?
    let equippedList: [WireEquipped]?

    enum CodingKeys: String, CodingKey {
        case id = "Id", level = "Level", promotionLevel = "PromotionLevel", talentLevel = "TalentLevel"
        case coreSkillEnhancement = "CoreSkillEnhancement", skillLevelList = "SkillLevelList", weapon = "Weapon"
        case equippedList = "EquippedList"
    }

    func build(calculator: StatCalculator) -> AgentBuild? {
        let tables = calculator.tables
        guard let progression = StatCalculator.Progression(level: level, promotion: promotionLevel,
                                                           coreEnhancement: coreSkillEnhancement)
        else { return nil }
        var engine: EquippedEngine?
        if let weapon {
            guard let rarity = tables.engines[weapon.id]?.rarity else { return nil }
            engine = EquippedEngine(id: weapon.id, rarity: rarity, level: weapon.level,
                                    modification: weapon.breakLevel, refinement: weapon.upgradeLevel)
        }
        var discs: [DriveDisc] = []
        guard (equippedList?.count ?? 0) <= DiscSlot.allCases.count else { return nil }
        for equipped in equippedList ?? [] {
            guard let disc = equipped.disc(tables: tables) else { return nil }
            discs.append(disc)
        }
        guard let skills, let stats = try? calculator.stats(for: AgentID(id), progression: progression, engine: engine,
                                                discs: discs)
        else { return nil }
        return AgentBuild(agentID: AgentID(id), source: .enka, level: level, mindscape: talentLevel, engine: engine,
                          discs: discs, skills: skills, stats: stats)
    }

    private var skills: [SkillKind: Int]? {
        // Enka docs: Mindscape 3 adds 2 to skill levels and Mindscape 5 adds 4; Core Skill keeps its level.
        let bonus = talentLevel >= 5 ? 4 : talentLevel >= 3 ? 2 : 0
        var levels: [SkillKind: Int] = [:]
        for skill in skillLevelList ?? [] {
            guard let kind = skill.kind else { continue }
            let (level, overflow) = skill.level.addingReportingOverflow(kind == .core ? 0 : bonus)
            guard skill.level >= 0, !overflow else { return nil }
            levels[kind] = level
        }
        return levels
    }
}

private struct WireSkill: Decodable {
    let index: Int
    let level: Int

    enum CodingKeys: String, CodingKey { case index = "Index", level = "Level" }

    var kind: SkillKind? {
        switch index {
        case 0: .basic
        case 1: .special
        case 2: .dodge
        case 3: .chain
        case 5: .core
        case 6: .assist
        default: nil
        }
    }
}

private struct WireWeapon: Decodable {
    let id: Int
    let level: Int
    let breakLevel: Int
    let upgradeLevel: Int

    enum CodingKeys: String, CodingKey {
        case id = "Id", level = "Level", breakLevel = "BreakLevel", upgradeLevel = "UpgradeLevel"
    }
}

private struct WireEquipped: Decodable {
    let slot: Int
    let equipment: WireEquipment

    enum CodingKeys: String, CodingKey { case slot = "Slot", equipment = "Equipment" }

    func disc(tables: EnkaTables) -> DriveDisc? {
        guard let slot = DiscSlot(rawValue: slot),
              let row = tables.discs[equipment.id],
              let main = equipment.mainProperties.first,
              (0...EnkaTables.largestNumber).contains(main.propertyValue),
              let mainStat = StatKind(propertyID: main.propertyID),
              let mainValue = tables.discMainValue(base: main.propertyValue, rarity: row.rarity,
                                                   level: equipment.level)
        else { return nil }
        var subs: [DiscSubstat] = []
        for sub in equipment.randomProperties {
            guard (0...EnkaTables.largestNumber).contains(sub.propertyValue), (1...6).contains(sub.propertyLevel),
                  let stat = StatKind(propertyID: sub.propertyID) else { return nil }
            subs.append(DiscSubstat(StatAmount(stat, stat.value(fromRaw: Double(sub.propertyValue * sub.propertyLevel))),
                                    rolls: .exact(sub.propertyLevel)))
        }
        return DriveDisc(slot: slot, setID: row.setID, rarity: row.rarity, level: equipment.level,
                         main: StatAmount(mainStat, mainStat.value(fromRaw: Double(mainValue))), subs: subs)
    }
}

private struct WireEquipment: Decodable {
    let id: Int
    let level: Int
    let mainProperties: [WireProperty]
    let randomProperties: [WireProperty]

    enum CodingKeys: String, CodingKey {
        case id = "Id", level = "Level", randomProperties = "RandomPropertyList"
        case mainProperties = "MainPropertyList", documentedMainProperties = "MainStatList"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        level = try container.decode(Int.self, forKey: .level)
        mainProperties = try container.decodeIfPresent([WireProperty].self, forKey: .mainProperties)
            ?? container.decode([WireProperty].self, forKey: .documentedMainProperties)
        randomProperties = try container.decodeIfPresent([WireProperty].self, forKey: .randomProperties) ?? []
    }
}

private struct WireProperty: Decodable {
    let propertyID: Int
    let propertyValue: Int
    let propertyLevel: Int

    enum CodingKeys: String, CodingKey {
        case propertyID = "PropertyId", propertyValue = "PropertyValue", propertyLevel = "PropertyLevel"
    }
}
