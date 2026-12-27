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

private struct LossyArray<Element: Decodable>: Decodable {
    let elements: [Element]

    init(from decoder: Decoder) throws {
        if let direct = try? decoder.singleValueContainer().decode([Element].self) {
            elements = direct
            return
        }
        var container = try decoder.unkeyedContainer()
        var result: [Element] = []
        if let count = container.count { result.reserveCapacity(count) }
        while !container.isAtEnd {
            if let value = (try? container.decode(LossyDecodable<Element>.self))?.value {
                result.append(value)
            }
        }
        elements = result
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
    let skillLevelList: [WireSkill]?
    let weapon: LossyDecodable<WireWeapon>?
    let equippedList: [WireEquipped]?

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
        skillLevelList = try container.decodeIfPresent(LossyArray<WireSkill>.self, forKey: .skillLevelList)?.elements
        weapon = try container.decodeIfPresent(LossyDecodable<WireWeapon>.self, forKey: .weapon)
        equippedList = try container.decodeIfPresent(LossyArray<WireEquipped>.self, forKey: .equippedList)?.elements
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
        var slot0: DriveDisc?, slot1: DriveDisc?, slot2: DriveDisc?
        var slot3: DriveDisc?, slot4: DriveDisc?, slot5: DriveDisc?
        var discCount = 0
        if let equippedList {
            for equipped in equippedList {
                switch equipped.disc(tables: tables) {
                case .resolved(let disc):
                    switch disc.slot {
                    case .one: if slot0 == nil { slot0 = disc; discCount &+= 1 }
                    case .two: if slot1 == nil { slot1 = disc; discCount &+= 1 }
                    case .three: if slot2 == nil { slot2 = disc; discCount &+= 1 }
                    case .four: if slot3 == nil { slot3 = disc; discCount &+= 1 }
                    case .five: if slot4 == nil { slot4 = disc; discCount &+= 1 }
                    case .six: if slot5 == nil { slot5 = disc; discCount &+= 1 }
                    }
                case .skipUnknown:
                    continue
                case .corrupt:
                    return nil
                }
            }
        }
        var discs: [DriveDisc] = []
        discs.reserveCapacity(discCount)
        if let d = slot0 { discs.append(d) }
        if let d = slot1 { discs.append(d) }
        if let d = slot2 { discs.append(d) }
        if let d = slot3 { discs.append(d) }
        if let d = slot4 { discs.append(d) }
        if let d = slot5 { discs.append(d) }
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
        if let skillLevelList {
            levels.reserveCapacity(skillLevelList.count)
            for skill in skillLevelList {
                guard let kind = skill.kind else { continue }
                let (level, overflow) = skill.level.addingReportingOverflow(kind == .core ? 0 : bonus)
                guard skill.level >= 0, !overflow else { return nil }
                levels[kind] = level
            }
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
              tables.discSets[row.setID] != nil
        else { return .skipUnknown }
        var mainStat: StatKind?
        var base = 0
        for main in equipment.mainProperties {
            if let stat = StatKind(propertyID: main.propertyID), slot.allowedMainStats.contains(stat) {
                mainStat = stat
                base = main.propertyValue
                break
            }
        }
        guard let mainStat else { return .skipUnknown }
        guard (0...EnkaTables.largestNumber).contains(base) else { return .corrupt }
        guard let mainValue = tables.discMainValue(base: base, rarity: row.rarity, level: equipment.level)
        else { return .skipUnknown }
        var subs: [DiscSubstat] = []
        subs.reserveCapacity(4)
        for sub in equipment.randomProperties {
            guard let rolls = sub.propertyLevel, let stat = StatKind(propertyID: sub.propertyID),
                  stat != mainStat,
                  DiscSlot.substatPool.contains(stat),
                  !subs.contains(where: { $0.amount.stat == stat }),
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
        mainProperties = try container.decodeIfPresent(LossyArray<WireProperty>.self, forKey: .mainProperties)?.elements
            ?? container.decodeIfPresent(LossyArray<WireProperty>.self, forKey: .documentedMainProperties)?.elements
            ?? []
        randomProperties = try container.decodeIfPresent(LossyArray<WireProperty>.self,
                                                         forKey: .randomProperties)?.elements ?? []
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
