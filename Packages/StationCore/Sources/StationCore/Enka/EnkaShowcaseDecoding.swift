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
        var seen = Set<AgentID>()
        for entry in avatars {
            switch entry {
            case .avatar(let avatar):
                guard !seen.contains(AgentID(avatar.id)) else { continue }
                if let build = avatar.build(calculator: calculator) {
                    seen.insert(build.agentID)
                    builds.append(build)
                } else {
                    unresolved.append(AgentID(avatar.id))
                }
            case .unresolvedID(let id):
                unresolved.append(AgentID(id))
            case .unreadable:
                continue
            }
        }
        self.builds = builds
        unresolvedAgents = unresolved.filter { seen.insert($0).inserted }
        refreshesAt = fetchedAt.addingTimeInterval(TimeInterval(min(max(0, wire.ttl ?? 0), Self.longestWait)))
    }
}

private extension Optional<Int> {
    var nonZero: Int? { self == 0 ? nil : self }
}

private struct LossyDecodable<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: Decoder) throws {
        value = try? decoder.singleValueContainer().decode(Value.self)
    }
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
    let avatarList: [WireAvatarEntry]?

    enum CodingKeys: String, CodingKey { case avatarList = "AvatarList" }
}

private enum WireAvatarEntry: Decodable {
    case avatar(WireAvatar)
    case unresolvedID(Int)
    case unreadable

    private struct IDOnly: Decodable {
        let id: Int
        enum CodingKeys: String, CodingKey { case id = "Id" }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let avatar = try? container.decode(WireAvatar.self) {
            self = .avatar(avatar)
        } else if let stub = try? container.decode(IDOnly.self) {
            self = .unresolvedID(stub.id)
        } else {
            self = .unreadable
        }
    }
}

private struct WireAvatar: Decodable {
    let id: Int
    let level: Int
    let promotionLevel: Int
    let talentLevel: Int
    let coreSkillEnhancement: Int
    let skillLevelList: [LossyDecodable<WireSkill>]?
    let weapon: LossyDecodable<WireWeapon>?
    let equippedList: [LossyDecodable<WireEquipped>]?

    enum CodingKeys: String, CodingKey {
        case id = "Id", level = "Level", promotionLevel = "PromotionLevel", talentLevel = "TalentLevel"
        case coreSkillEnhancement = "CoreSkillEnhancement", skillLevelList = "SkillLevelList", weapon = "Weapon"
        case equippedList = "EquippedList"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        level = try container.decode(Int.self, forKey: .level)
        promotionLevel = try container.decodeIfPresent(Int.self, forKey: .promotionLevel) ?? 1
        talentLevel = try container.decodeIfPresent(Int.self, forKey: .talentLevel) ?? 0
        coreSkillEnhancement = try container.decodeIfPresent(Int.self, forKey: .coreSkillEnhancement) ?? 0
        skillLevelList = try container.decodeIfPresent([LossyDecodable<WireSkill>].self, forKey: .skillLevelList)
        weapon = try container.decodeIfPresent(LossyDecodable<WireWeapon>.self, forKey: .weapon)
        equippedList = try container.decodeIfPresent([LossyDecodable<WireEquipped>].self, forKey: .equippedList)
    }

    func build(calculator: StatCalculator) -> AgentBuild? {
        let tables = calculator.tables
        guard let progression = StatCalculator.Progression(level: level, promotion: promotionLevel,
                                                           coreEnhancement: coreSkillEnhancement)
        else { return nil }
        var engine: EquippedEngine?
        if let weapon = weapon?.value, (1...5).contains(weapon.upgradeLevel), let row = tables.engines[weapon.id] {
            let candidate = EquippedEngine(id: weapon.id, rarity: row.rarity, level: weapon.level,
                                           modification: weapon.breakLevel, refinement: weapon.upgradeLevel)
            if tables.engineStats(candidate) != nil {
                engine = candidate
            }
        }
        var discsBySlot: [DiscSlot: DriveDisc] = [:]
        for equipped in (equippedList ?? []).compactMap(\.value) {
            switch equipped.disc(tables: tables) {
            case .resolved(let disc):
                if discsBySlot[disc.slot] == nil {
                    discsBySlot[disc.slot] = disc
                }
            case .skipUnknown:
                continue
            case .corrupt:
                return nil
            }
        }
        let discs = DiscSlot.allCases.compactMap { discsBySlot[$0] }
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
        for skill in (skillLevelList ?? []).compactMap(\.value) {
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

private enum DiscDecodeOutcome {
    case resolved(DriveDisc)
    case skipUnknown
    case corrupt
}

private struct WireEquipped: Decodable {
    let slot: Int
    let equipment: WireEquipment

    enum CodingKeys: String, CodingKey { case slot = "Slot", equipment = "Equipment" }

    func disc(tables: EnkaTables) -> DiscDecodeOutcome {
        guard let slot = DiscSlot(rawValue: slot),
              let row = tables.discs[equipment.id],
              tables.discSets[row.setID] != nil,
              let (mainStat, base) = equipment.mainProperties.lazy.compactMap({ entry -> (StatKind, Int)? in
                  guard let main = entry.value, let stat = StatKind(propertyID: main.propertyID),
                        slot.allowedMainStats.contains(stat) else { return nil }
                  return (stat, main.propertyValue)
              }).first
        else { return .skipUnknown }
        guard (0...EnkaTables.largestNumber).contains(base) else { return .corrupt }
        guard let mainValue = tables.discMainValue(base: base, rarity: row.rarity, level: equipment.level)
        else { return .skipUnknown }
        var subs: [DiscSubstat] = []
        var seenStats: Set<StatKind> = [mainStat]
        for sub in equipment.randomProperties.compactMap(\.value) {
            guard let rolls = sub.propertyLevel, let stat = StatKind(propertyID: sub.propertyID),
                  DiscSlot.substatPool.contains(stat),
                  seenStats.insert(stat).inserted,
                  subs.count < 4 else { continue }
            guard (0...EnkaTables.largestNumber).contains(sub.propertyValue),
                  (1...6).contains(rolls) else { return .corrupt }
            subs.append(DiscSubstat(StatAmount(stat, stat.value(fromRaw: Double(sub.propertyValue * rolls))),
                                    rolls: .exact(rolls)))
        }
        guard let disc = DriveDisc(slot: slot, setID: row.setID, rarity: row.rarity, level: equipment.level,
                                   main: StatAmount(mainStat, mainStat.value(fromRaw: Double(mainValue))),
                                   subs: subs)
        else { return .skipUnknown }
        return .resolved(disc)
    }
}

private struct WireEquipment: Decodable {
    let id: Int
    let level: Int
    let mainProperties: [LossyDecodable<WireProperty>]
    let randomProperties: [LossyDecodable<WireProperty>]

    enum CodingKeys: String, CodingKey {
        case id = "Id", level = "Level", randomProperties = "RandomPropertyList"
        case mainProperties = "MainPropertyList", documentedMainProperties = "MainStatList"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        level = try container.decode(Int.self, forKey: .level)
        mainProperties = try container.decodeIfPresent([LossyDecodable<WireProperty>].self, forKey: .mainProperties)
            ?? container.decodeIfPresent([LossyDecodable<WireProperty>].self, forKey: .documentedMainProperties)
            ?? []
        randomProperties = try container.decodeIfPresent([LossyDecodable<WireProperty>].self,
                                                         forKey: .randomProperties) ?? []
    }
}

private struct WireProperty: Decodable {
    let propertyID: Int
    let propertyValue: Int
    let propertyLevel: Int?

    enum CodingKeys: String, CodingKey {
        case propertyID = "PropertyId", propertyValue = "PropertyValue", propertyLevel = "PropertyLevel"
    }
}
