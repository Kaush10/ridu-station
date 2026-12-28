import Foundation

extension EnkaShowcase {
    /// Enka asks for a minute or so between reads. A wild answer would otherwise block the showcase for good, or reach
    /// past the dates the archive can save.
    private static let longestWait = 86_400

    /// Reads an Enka `/api/zzz/uid/<uid>` response.
    public init(response data: Data, uid: GameUID, calculator: StatCalculator, fetchedAt: Date) throws(EnkaError) {
        let wire: WireResponse
        if let fast = FastEnkaShowcaseParser.decode(data) {
            wire = fast
        } else if let fallback = try? JSONDecoder().decode(WireResponse.self, from: data) {
            wire = fallback
        } else {
            throw .malformedResponse
        }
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

    init(value: Value?) {
        self.value = value
    }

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

    init(id: Int, level: Int, promotionLevel: Int, talentLevel: Int, coreSkillEnhancement: Int,
         skillLevelList: [WireSkill]?, weapon: LossyDecodable<WireWeapon>?, equippedList: [WireEquipped]?) {
        self.id = id
        self.level = level
        self.promotionLevel = promotionLevel
        self.talentLevel = talentLevel
        self.coreSkillEnhancement = coreSkillEnhancement
        self.skillLevelList = skillLevelList
        self.weapon = weapon
        self.equippedList = equippedList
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
            if tables.engineStatPair(candidate) != nil {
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
            if let stat = StatKind(propertyID: main.propertyID), slot.allowsMainStat(stat) {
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
        var seenSubMask: UInt32 = 0
        for sub in equipment.randomProperties {
            guard let rolls = sub.propertyLevel, let stat = StatKind(propertyID: sub.propertyID),
                  stat != mainStat,
                  DiscSlot.isSubstat(stat),
                  (seenSubMask & stat.bitMask) == 0,
                  subs.count < 4 else { continue }
            guard (0...EnkaTables.largestNumber).contains(sub.propertyValue),
                  (1...6).contains(rolls) else { return .corrupt }
            seenSubMask |= stat.bitMask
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

    init(id: Int, level: Int, mainProperties: [WireProperty], randomProperties: [WireProperty]) {
        self.id = id
        self.level = level
        self.mainProperties = mainProperties
        self.randomProperties = randomProperties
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

/// Fast UTF-8 byte scanner for clean Enka `/api/zzz/uid/<uid>` JSON responses.
/// Returns `nil` on any escape sequence, unexpected value type, or lossy edge case so `JSONDecoder`
/// preserves every lossy and error contract identically.
private enum FastEnkaShowcaseParser {
    // A repeated field must go through JSONDecoder, even if its first value was null.
    private struct SeenFields {
        enum Field: Int {
            case ttl, playerInfo, socialDetail, showcaseDetail, profileDetail, desc
            case level, nickname, avatarID, profileID, callingCardID, avatarList
            case id, weapon, talentLevel, equippedList, promotionLevel, skillLevelList, coreSkillEnhancement
            case index, breakLevel, upgradeLevel, slot, equipment, mainStatList, mainPropertyList, randomPropertyList
            case propertyID, propertyValue, propertyLevel
        }

        private var bits: UInt64 = 0

        @inline(__always)
        mutating func insert(_ field: Field) -> Bool {
            let bit = UInt64(1) << field.rawValue
            guard bits & bit == 0 else { return false }
            bits |= bit
            return true
        }
    }

    static func decode(_ data: Data) -> WireResponse? {
        data.withUnsafeBytes { raw in
            guard let ptr = raw.bindMemory(to: UInt8.self).baseAddress else { return nil }
            let count = raw.count
            var i = 0
            skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x7B else { return nil }
            i &+= 1
            var ttl: Int?
            var playerInfo: WirePlayerInfo?
            skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] != 0x7D {
                var seen = SeenFields()
                while true {
                    guard let (keyStart, keyLen) = parseKey(ptr, count, &i) else { return nil }
                    if keyLen == 3 && equalsLiteral(ptr, keyStart, 3, "ttl") {
                        guard seen.insert(.ttl) else { return nil }
                        if consumeNull(ptr, count, &i) {
                            ttl = nil
                        } else if let v = parseSignedInt(ptr, count, &i) {
                            ttl = v
                        } else {
                            return nil
                        }
                    } else if keyLen == 10 && equalsLiteral(ptr, keyStart, 10, "PlayerInfo") {
                        guard seen.insert(.playerInfo) else { return nil }
                        guard let info = parsePlayerInfo(ptr, count, &i) else { return nil }
                        playerInfo = info
                    } else {
                        guard skipJSONValue(ptr, count, &i) else { return nil }
                    }
                    skipWS(ptr, count, &i)
                    guard i < count else { return nil }
                    if ptr[i] == 0x2C { i &+= 1; continue }
                    if ptr[i] == 0x7D { i &+= 1; break }
                    return nil
                }
            } else {
                i &+= 1
            }
            skipWS(ptr, count, &i)
            guard i == count, let playerInfo else { return nil }
            return WireResponse(ttl: ttl, playerInfo: playerInfo)
        }
    }

    private static func parsePlayerInfo(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> WirePlayerInfo? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        var social: WireSocialDetail?
        var showcase: WireShowcaseDetail?
        skipWS(ptr, count, &i)
        guard i < count else { return nil }
        if ptr[i] != 0x7D {
            var seen = SeenFields()
            while true {
                guard let (keyStart, keyLen) = parseKey(ptr, count, &i) else { return nil }
                if keyLen == 12 && equalsLiteral(ptr, keyStart, 12, "SocialDetail") {
                    guard seen.insert(.socialDetail) else { return nil }
                    guard let s = parseSocialDetail(ptr, count, &i) else { return nil }
                    social = s
                } else if keyLen == 14 && equalsLiteral(ptr, keyStart, 14, "ShowcaseDetail") {
                    guard seen.insert(.showcaseDetail) else { return nil }
                    if consumeNull(ptr, count, &i) {
                        showcase = nil
                    } else if let s = parseShowcaseDetail(ptr, count, &i) {
                        showcase = s
                    } else {
                        return nil
                    }
                } else {
                    guard skipJSONValue(ptr, count, &i) else { return nil }
                }
                skipWS(ptr, count, &i)
                guard i < count else { return nil }
                if ptr[i] == 0x2C { i &+= 1; continue }
                if ptr[i] == 0x7D { i &+= 1; break }
                return nil
            }
        } else {
            i &+= 1
        }
        guard let social else { return nil }
        return WirePlayerInfo(socialDetail: social, showcaseDetail: showcase)
    }

    private static func parseSocialDetail(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> WireSocialDetail? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        var profile: WireProfileDetail?
        var desc: String?
        skipWS(ptr, count, &i)
        guard i < count else { return nil }
        if ptr[i] != 0x7D {
            var seen = SeenFields()
            while true {
                guard let (keyStart, keyLen) = parseKey(ptr, count, &i) else { return nil }
                if keyLen == 13 && equalsLiteral(ptr, keyStart, 13, "ProfileDetail") {
                    guard seen.insert(.profileDetail) else { return nil }
                    guard let p = parseProfileDetail(ptr, count, &i) else { return nil }
                    profile = p
                } else if keyLen == 4 && equalsLiteral(ptr, keyStart, 4, "Desc") {
                    guard seen.insert(.desc) else { return nil }
                    if consumeNull(ptr, count, &i) {
                        desc = nil
                    } else if let s = parsePlainString(ptr, count, &i) {
                        desc = s
                    } else {
                        return nil
                    }
                } else {
                    guard skipJSONValue(ptr, count, &i) else { return nil }
                }
                skipWS(ptr, count, &i)
                guard i < count else { return nil }
                if ptr[i] == 0x2C { i &+= 1; continue }
                if ptr[i] == 0x7D { i &+= 1; break }
                return nil
            }
        } else {
            i &+= 1
        }
        guard let profile else { return nil }
        return WireSocialDetail(profileDetail: profile, desc: desc)
    }

    private static func parseProfileDetail(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> WireProfileDetail? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        var nickname: String?
        var level: Int?
        var profileID: Int?
        var callingCardID: Int?
        var avatarID: Int?
        skipWS(ptr, count, &i)
        guard i < count else { return nil }
        if ptr[i] != 0x7D {
            var seen = SeenFields()
            while true {
                guard let (keyStart, keyLen) = parseKey(ptr, count, &i) else { return nil }
                switch keyLen {
                case 5 where equalsLiteral(ptr, keyStart, 5, "Level"):
                    guard seen.insert(.level) else { return nil }
                    guard let v = parseSignedInt(ptr, count, &i) else { return nil }
                    level = v
                case 8 where equalsLiteral(ptr, keyStart, 8, "Nickname"):
                    guard seen.insert(.nickname) else { return nil }
                    guard let s = parsePlainString(ptr, count, &i) else { return nil }
                    nickname = s
                case 8 where equalsLiteral(ptr, keyStart, 8, "AvatarId"):
                    guard seen.insert(.avatarID) else { return nil }
                    if consumeNull(ptr, count, &i) { avatarID = nil }
                    else if let v = parseSignedInt(ptr, count, &i) { avatarID = v }
                    else { return nil }
                case 9 where equalsLiteral(ptr, keyStart, 9, "ProfileId"):
                    guard seen.insert(.profileID) else { return nil }
                    if consumeNull(ptr, count, &i) { profileID = nil }
                    else if let v = parseSignedInt(ptr, count, &i) { profileID = v }
                    else { return nil }
                case 13 where equalsLiteral(ptr, keyStart, 13, "CallingCardId"):
                    guard seen.insert(.callingCardID) else { return nil }
                    if consumeNull(ptr, count, &i) { callingCardID = nil }
                    else if let v = parseSignedInt(ptr, count, &i) { callingCardID = v }
                    else { return nil }
                default:
                    guard skipJSONValue(ptr, count, &i) else { return nil }
                }
                skipWS(ptr, count, &i)
                guard i < count else { return nil }
                if ptr[i] == 0x2C { i &+= 1; continue }
                if ptr[i] == 0x7D { i &+= 1; break }
                return nil
            }
        } else {
            i &+= 1
        }
        guard let nickname, let level else { return nil }
        return WireProfileDetail(nickname: nickname, level: level, profileID: profileID,
                                 callingCardID: callingCardID, avatarID: avatarID)
    }

    private static func parseShowcaseDetail(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> WireShowcaseDetail? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        var avatars: [WireAvatarEntry]?
        skipWS(ptr, count, &i)
        guard i < count else { return nil }
        if ptr[i] != 0x7D {
            var seen = SeenFields()
            while true {
                guard let (keyStart, keyLen) = parseKey(ptr, count, &i) else { return nil }
                if keyLen == 10 && equalsLiteral(ptr, keyStart, 10, "AvatarList") {
                    guard seen.insert(.avatarList) else { return nil }
                    if consumeNull(ptr, count, &i) {
                        avatars = nil
                    } else if let list = parseAvatarList(ptr, count, &i) {
                        avatars = list
                    } else {
                        return nil
                    }
                } else {
                    guard skipJSONValue(ptr, count, &i) else { return nil }
                }
                skipWS(ptr, count, &i)
                guard i < count else { return nil }
                if ptr[i] == 0x2C { i &+= 1; continue }
                if ptr[i] == 0x7D { i &+= 1; break }
                return nil
            }
        } else {
            i &+= 1
        }
        return WireShowcaseDetail(avatarList: avatars)
    }

    private static func parseAvatarList(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> [WireAvatarEntry]? {
        guard i < count, ptr[i] == 0x5B else { return nil }
        i &+= 1
        skipWS(ptr, count, &i)
        guard i < count else { return nil }
        var result: [WireAvatarEntry] = []
        if ptr[i] == 0x5D { i &+= 1; return result }
        result.reserveCapacity(6)
        while true {
            skipWS(ptr, count, &i)
            guard let avatar = parseAvatar(ptr, count, &i) else { return nil }
            result.append(.avatar(avatar))
            skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x5D { i &+= 1; return result }
            return nil
        }
    }

    private static func parseAvatar(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> WireAvatar? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        var id: Int?
        var level: Int?
        var promotionLevel = 1
        var talentLevel = 0
        var coreSkillEnhancement = 0
        var skills: [WireSkill]?
        var weapon: WireWeapon?
        var equipped: [WireEquipped]?
        skipWS(ptr, count, &i)
        guard i < count else { return nil }
        if ptr[i] != 0x7D {
            var seen = SeenFields()
            while true {
                guard let (keyStart, keyLen) = parseKey(ptr, count, &i) else { return nil }
                switch keyLen {
                case 2 where equalsLiteral(ptr, keyStart, 2, "Id"):
                    guard seen.insert(.id) else { return nil }
                    guard let v = parseSignedInt(ptr, count, &i) else { return nil }
                    id = v
                case 5 where equalsLiteral(ptr, keyStart, 5, "Level"):
                    guard seen.insert(.level) else { return nil }
                    guard let v = parseSignedInt(ptr, count, &i) else { return nil }
                    level = v
                case 6 where equalsLiteral(ptr, keyStart, 6, "Weapon"):
                    guard seen.insert(.weapon) else { return nil }
                    if consumeNull(ptr, count, &i) { weapon = nil }
                    else if let w = parseWeapon(ptr, count, &i) { weapon = w }
                    else { return nil }
                case 11 where equalsLiteral(ptr, keyStart, 11, "TalentLevel"):
                    guard seen.insert(.talentLevel) else { return nil }
                    if !consumeNull(ptr, count, &i) {
                        guard let v = parseSignedInt(ptr, count, &i) else { return nil }
                        talentLevel = v
                    }
                case 12 where equalsLiteral(ptr, keyStart, 12, "EquippedList"):
                    guard seen.insert(.equippedList) else { return nil }
                    if consumeNull(ptr, count, &i) { equipped = nil }
                    else if let list = parseEquippedList(ptr, count, &i) { equipped = list }
                    else { return nil }
                case 14 where equalsLiteral(ptr, keyStart, 14, "PromotionLevel"):
                    guard seen.insert(.promotionLevel) else { return nil }
                    if !consumeNull(ptr, count, &i) {
                        guard let v = parseSignedInt(ptr, count, &i) else { return nil }
                        promotionLevel = v
                    }
                case 14 where equalsLiteral(ptr, keyStart, 14, "SkillLevelList"):
                    guard seen.insert(.skillLevelList) else { return nil }
                    if consumeNull(ptr, count, &i) { skills = nil }
                    else if let list = parseSkillList(ptr, count, &i) { skills = list }
                    else { return nil }
                case 20 where equalsLiteral(ptr, keyStart, 20, "CoreSkillEnhancement"):
                    guard seen.insert(.coreSkillEnhancement) else { return nil }
                    if !consumeNull(ptr, count, &i) {
                        guard let v = parseSignedInt(ptr, count, &i) else { return nil }
                        coreSkillEnhancement = v
                    }
                default:
                    guard skipJSONValue(ptr, count, &i) else { return nil }
                }
                skipWS(ptr, count, &i)
                guard i < count else { return nil }
                if ptr[i] == 0x2C { i &+= 1; continue }
                if ptr[i] == 0x7D { i &+= 1; break }
                return nil
            }
        } else {
            i &+= 1
        }
        guard let id, let level else { return nil }
        return WireAvatar(
            id: id, level: level, promotionLevel: promotionLevel, talentLevel: talentLevel,
            coreSkillEnhancement: coreSkillEnhancement, skillLevelList: skills,
            weapon: weapon.map(LossyDecodable.init(value:)), equippedList: equipped
        )
    }

    private static func parseSkillList(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> [WireSkill]? {
        guard i < count, ptr[i] == 0x5B else { return nil }
        i &+= 1
        skipWS(ptr, count, &i)
        guard i < count else { return nil }
        var result: [WireSkill] = []
        if ptr[i] == 0x5D { i &+= 1; return result }
        result.reserveCapacity(6)
        while true {
            skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x7B else { return nil }
            i &+= 1
            var index: Int?
            var level: Int?
            skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] != 0x7D {
                var seen = SeenFields()
                while true {
                    guard let (keyStart, keyLen) = parseKey(ptr, count, &i) else { return nil }
                    if keyLen == 5 && equalsLiteral(ptr, keyStart, 5, "Index") {
                        guard seen.insert(.index) else { return nil }
                        guard let v = parseSignedInt(ptr, count, &i) else { return nil }
                        index = v
                    } else if keyLen == 5 && equalsLiteral(ptr, keyStart, 5, "Level") {
                        guard seen.insert(.level) else { return nil }
                        guard let v = parseSignedInt(ptr, count, &i) else { return nil }
                        level = v
                    } else {
                        guard skipJSONValue(ptr, count, &i) else { return nil }
                    }
                    skipWS(ptr, count, &i)
                    guard i < count else { return nil }
                    if ptr[i] == 0x2C { i &+= 1; continue }
                    if ptr[i] == 0x7D { i &+= 1; break }
                    return nil
                }
            } else {
                i &+= 1
            }
            guard let index, let level else { return nil }
            result.append(WireSkill(index: index, level: level))
            skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x5D { i &+= 1; return result }
            return nil
        }
    }

    private static func parseWeapon(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> WireWeapon? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        var id: Int?
        var level: Int?
        var breakLevel: Int?
        var upgradeLevel: Int?
        skipWS(ptr, count, &i)
        guard i < count else { return nil }
        if ptr[i] != 0x7D {
            var seen = SeenFields()
            while true {
                guard let (keyStart, keyLen) = parseKey(ptr, count, &i) else { return nil }
                switch keyLen {
                case 2 where equalsLiteral(ptr, keyStart, 2, "Id"):
                    guard seen.insert(.id) else { return nil }
                    guard let v = parseSignedInt(ptr, count, &i) else { return nil }
                    id = v
                case 5 where equalsLiteral(ptr, keyStart, 5, "Level"):
                    guard seen.insert(.level) else { return nil }
                    guard let v = parseSignedInt(ptr, count, &i) else { return nil }
                    level = v
                case 10 where equalsLiteral(ptr, keyStart, 10, "BreakLevel"):
                    guard seen.insert(.breakLevel) else { return nil }
                    guard let v = parseSignedInt(ptr, count, &i) else { return nil }
                    breakLevel = v
                case 12 where equalsLiteral(ptr, keyStart, 12, "UpgradeLevel"):
                    guard seen.insert(.upgradeLevel) else { return nil }
                    guard let v = parseSignedInt(ptr, count, &i) else { return nil }
                    upgradeLevel = v
                default:
                    guard skipJSONValue(ptr, count, &i) else { return nil }
                }
                skipWS(ptr, count, &i)
                guard i < count else { return nil }
                if ptr[i] == 0x2C { i &+= 1; continue }
                if ptr[i] == 0x7D { i &+= 1; break }
                return nil
            }
        } else {
            i &+= 1
        }
        guard let id, let level, let breakLevel, let upgradeLevel else { return nil }
        return WireWeapon(id: id, level: level, breakLevel: breakLevel, upgradeLevel: upgradeLevel)
    }

    private static func parseEquippedList(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> [WireEquipped]? {
        guard i < count, ptr[i] == 0x5B else { return nil }
        i &+= 1
        skipWS(ptr, count, &i)
        guard i < count else { return nil }
        var result: [WireEquipped] = []
        if ptr[i] == 0x5D { i &+= 1; return result }
        result.reserveCapacity(6)
        while true {
            skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x7B else { return nil }
            i &+= 1
            var slot: Int?
            var equipment: WireEquipment?
            skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] != 0x7D {
                var seen = SeenFields()
                while true {
                    guard let (keyStart, keyLen) = parseKey(ptr, count, &i) else { return nil }
                    if keyLen == 4 && equalsLiteral(ptr, keyStart, 4, "Slot") {
                        guard seen.insert(.slot) else { return nil }
                        guard let v = parseSignedInt(ptr, count, &i) else { return nil }
                        slot = v
                    } else if keyLen == 9 && equalsLiteral(ptr, keyStart, 9, "Equipment") {
                        guard seen.insert(.equipment) else { return nil }
                        guard let eq = parseEquipment(ptr, count, &i) else { return nil }
                        equipment = eq
                    } else {
                        guard skipJSONValue(ptr, count, &i) else { return nil }
                    }
                    skipWS(ptr, count, &i)
                    guard i < count else { return nil }
                    if ptr[i] == 0x2C { i &+= 1; continue }
                    if ptr[i] == 0x7D { i &+= 1; break }
                    return nil
                }
            } else {
                i &+= 1
            }
            guard let slot, let equipment else { return nil }
            result.append(WireEquipped(slot: slot, equipment: equipment))
            skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x5D { i &+= 1; return result }
            return nil
        }
    }

    private static func parseEquipment(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> WireEquipment? {
        guard i < count, ptr[i] == 0x7B else { return nil }
        i &+= 1
        var id: Int?
        var level: Int?
        var mainProps: [WireProperty]?
        var docMainProps: [WireProperty]?
        var randomProps: [WireProperty]?
        skipWS(ptr, count, &i)
        guard i < count else { return nil }
        if ptr[i] != 0x7D {
            var seen = SeenFields()
            while true {
                guard let (keyStart, keyLen) = parseKey(ptr, count, &i) else { return nil }
                switch keyLen {
                case 2 where equalsLiteral(ptr, keyStart, 2, "Id"):
                    guard seen.insert(.id) else { return nil }
                    guard let v = parseSignedInt(ptr, count, &i) else { return nil }
                    id = v
                case 5 where equalsLiteral(ptr, keyStart, 5, "Level"):
                    guard seen.insert(.level) else { return nil }
                    guard let v = parseSignedInt(ptr, count, &i) else { return nil }
                    level = v
                case 12 where equalsLiteral(ptr, keyStart, 12, "MainStatList"):
                    guard seen.insert(.mainStatList) else { return nil }
                    if consumeNull(ptr, count, &i) { docMainProps = nil }
                    else if let list = parsePropertyList(ptr, count, &i) { docMainProps = list }
                    else { return nil }
                case 16 where equalsLiteral(ptr, keyStart, 16, "MainPropertyList"):
                    guard seen.insert(.mainPropertyList) else { return nil }
                    if consumeNull(ptr, count, &i) { mainProps = nil }
                    else if let list = parsePropertyList(ptr, count, &i) { mainProps = list }
                    else { return nil }
                case 18 where equalsLiteral(ptr, keyStart, 18, "RandomPropertyList"):
                    guard seen.insert(.randomPropertyList) else { return nil }
                    if consumeNull(ptr, count, &i) { randomProps = nil }
                    else if let list = parsePropertyList(ptr, count, &i) { randomProps = list }
                    else { return nil }
                default:
                    guard skipJSONValue(ptr, count, &i) else { return nil }
                }
                skipWS(ptr, count, &i)
                guard i < count else { return nil }
                if ptr[i] == 0x2C { i &+= 1; continue }
                if ptr[i] == 0x7D { i &+= 1; break }
                return nil
            }
        } else {
            i &+= 1
        }
        guard let id, let level else { return nil }
        return WireEquipment(id: id, level: level, mainProperties: mainProps ?? docMainProps ?? [],
                             randomProperties: randomProps ?? [])
    }

    private static func parsePropertyList(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> [WireProperty]? {
        guard i < count, ptr[i] == 0x5B else { return nil }
        i &+= 1
        skipWS(ptr, count, &i)
        guard i < count else { return nil }
        var result: [WireProperty] = []
        if ptr[i] == 0x5D { i &+= 1; return result }
        result.reserveCapacity(4)
        while true {
            skipWS(ptr, count, &i)
            guard i < count, ptr[i] == 0x7B else { return nil }
            i &+= 1
            var propID: Int?
            var propVal: Int?
            var propLevel: Int?
            skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] != 0x7D {
                var seen = SeenFields()
                while true {
                    guard let (keyStart, keyLen) = parseKey(ptr, count, &i) else { return nil }
                    if keyLen == 10 && equalsLiteral(ptr, keyStart, 10, "PropertyId") {
                        guard seen.insert(.propertyID) else { return nil }
                        guard let v = parseSignedInt(ptr, count, &i) else { return nil }
                        propID = v
                    } else if keyLen == 13 && equalsLiteral(ptr, keyStart, 13, "PropertyValue") {
                        guard seen.insert(.propertyValue) else { return nil }
                        guard let v = parseSignedInt(ptr, count, &i) else { return nil }
                        propVal = v
                    } else if keyLen == 13 && equalsLiteral(ptr, keyStart, 13, "PropertyLevel") {
                        guard seen.insert(.propertyLevel) else { return nil }
                        if consumeNull(ptr, count, &i) { propLevel = nil }
                        else if let v = parseSignedInt(ptr, count, &i) { propLevel = v }
                        else { return nil }
                    } else {
                        guard skipJSONValue(ptr, count, &i) else { return nil }
                    }
                    skipWS(ptr, count, &i)
                    guard i < count else { return nil }
                    if ptr[i] == 0x2C { i &+= 1; continue }
                    if ptr[i] == 0x7D { i &+= 1; break }
                    return nil
                }
            } else {
                i &+= 1
            }
            guard let propID, let propVal else { return nil }
            result.append(WireProperty(propertyID: propID, propertyValue: propVal, propertyLevel: propLevel))
            skipWS(ptr, count, &i)
            guard i < count else { return nil }
            if ptr[i] == 0x2C { i &+= 1; continue }
            if ptr[i] == 0x5D { i &+= 1; return result }
            return nil
        }
    }

    @inline(__always)
    private static func skipWS(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) {
        while i < count {
            let b = ptr[i]
            if b == 0x20 || b == 0x0A || b == 0x0D || b == 0x09 { i &+= 1 } else { return }
        }
    }

    @inline(__always)
    private static func consumeNull(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> Bool {
        guard i &+ 4 <= count,
              ptr[i] == 0x6E, ptr[i &+ 1] == 0x75, ptr[i &+ 2] == 0x6C, ptr[i &+ 3] == 0x6C else { return false }
        i &+= 4
        return true
    }

    // Wire keys are ASCII. Let JSONDecoder validate other keys in their enclosing object.
    @inline(__always)
    private static func parseKey(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> (Int, Int)? {
        skipWS(ptr, count, &i)
        let start = i + 1
        guard skipPlainString(ptr, count, &i, asciiOnly: true) else { return nil }
        let length = i - 1 - start
        skipWS(ptr, count, &i)
        guard i < count, ptr[i] == 0x3A else { return nil }
        i += 1
        skipWS(ptr, count, &i)
        return (start, length)
    }

    @inline(__always)
    private static func skipPlainString(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int,
                                        asciiOnly: Bool = false) -> Bool {
        guard i < count, ptr[i] == 0x22 else { return false }
        i &+= 1
        while i < count {
            let b = ptr[i]
            if b == 0x22 { i &+= 1; return true }
            if b == 0x5C || b < 0x20 || (asciiOnly && b >= 0x80) { return false }
            i &+= 1
        }
        return false
    }

    @inline(__always)
    private static func parsePlainString(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> String? {
        let start = i
        guard skipPlainString(ptr, count, &i) else { return nil }
        let bytes = UnsafeBufferPointer(start: ptr + start + 1, count: i - start - 2)
        return String(validating: bytes, as: UTF8.self)
    }

    @inline(__always)
    private static func parseSignedInt(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> Int? {
        guard i < count else { return nil }
        var negative = false
        if ptr[i] == 0x2D {
            negative = true
            i &+= 1
        }
        let start = i
        var value: UInt64 = 0
        while i < count {
            let d = ptr[i] &- 0x30
            if d > 9 { break }
            let (mul, o1) = value.multipliedReportingOverflow(by: 10)
            let (add, o2) = mul.addingReportingOverflow(UInt64(d))
            guard !o1, !o2 else { return nil }
            value = add
            i &+= 1
        }
        guard i > start else { return nil }
        if i &- start > 1, ptr[start] == 0x30 { return nil }
        if i < count, (ptr[i] == 0x2E || ptr[i] == 0x65 || ptr[i] == 0x45) { return nil }
        if negative {
            if value == UInt64(Int.max) + 1 { return Int.min }
            guard value <= UInt64(Int.max) else { return nil }
            return -Int(value)
        }
        guard value <= UInt64(Int.max) else { return nil }
        return Int(value)
    }

    @inline(__always)
    private static func equalsLiteral(_ ptr: UnsafePointer<UInt8>, _ start: Int, _ len: Int, _ literal: StaticString) -> Bool {
        memcmp(ptr + start, literal.utf8Start, len) == 0
    }

    private static let maxSkipDepth = 64

    /// Strictly validates and skips RFC 8259 JSON values in ignored fields.
    /// Returns `false` on any escape sequence, raw control byte, mismatched delimiter,
    /// malformed literal/number, or deep nesting so `JSONDecoder` owns every edge case.
    private static func skipJSONValue(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int,
                                      depth: Int = 0) -> Bool {
        guard depth < maxSkipDepth else { return false }
        skipWS(ptr, count, &i)
        guard i < count else { return false }
        let b = ptr[i]
        switch b {
        case 0x22: // '"'
            return skipPlainString(ptr, count, &i)
        case 0x7B: // '{'
            i &+= 1
            skipWS(ptr, count, &i)
            guard i < count else { return false }
            if ptr[i] == 0x7D { i &+= 1; return true }
            while true {
                skipWS(ptr, count, &i)
                guard skipPlainString(ptr, count, &i) else { return false }
                skipWS(ptr, count, &i)
                guard i < count, ptr[i] == 0x3A else { return false }
                i &+= 1
                guard skipJSONValue(ptr, count, &i, depth: depth &+ 1) else { return false }
                skipWS(ptr, count, &i)
                guard i < count else { return false }
                if ptr[i] == 0x2C { i &+= 1; continue }
                if ptr[i] == 0x7D { i &+= 1; return true }
                return false
            }
        case 0x5B: // '['
            i &+= 1
            skipWS(ptr, count, &i)
            guard i < count else { return false }
            if ptr[i] == 0x5D { i &+= 1; return true }
            while true {
                guard skipJSONValue(ptr, count, &i, depth: depth &+ 1) else { return false }
                skipWS(ptr, count, &i)
                guard i < count else { return false }
                if ptr[i] == 0x2C { i &+= 1; continue }
                if ptr[i] == 0x5D { i &+= 1; return true }
                return false
            }
        case 0x74: // 'true'
            guard i &+ 4 <= count,
                  ptr[i &+ 1] == 0x72, ptr[i &+ 2] == 0x75, ptr[i &+ 3] == 0x65 else { return false }
            i &+= 4
            return true
        case 0x66: // 'false'
            guard i &+ 5 <= count,
                  ptr[i &+ 1] == 0x61, ptr[i &+ 2] == 0x6C, ptr[i &+ 3] == 0x73, ptr[i &+ 4] == 0x65 else { return false }
            i &+= 5
            return true
        case 0x6E: // 'null'
            return consumeNull(ptr, count, &i)
        case 0x2D, 0x30...0x39: // JSON number
            return skipJSONNumber(ptr, count, &i)
        default:
            return false
        }
    }

    private static func skipJSONNumber(_ ptr: UnsafePointer<UInt8>, _ count: Int, _ i: inout Int) -> Bool {
        if ptr[i] == 0x2D {
            i &+= 1
            guard i < count else { return false }
        }
        if ptr[i] == 0x30 {
            i &+= 1
            if i < count, ptr[i] &- 0x30 <= 9 { return false } // leading zero forbidden
        } else {
            let first = ptr[i] &- 0x31
            guard first <= 8 else { return false } // must start with '1'...'9'
            i &+= 1
            while i < count, ptr[i] &- 0x30 <= 9 { i &+= 1 }
        }
        if i < count, ptr[i] == 0x2E { // '.'
            i &+= 1
            let fracStart = i
            while i < count, ptr[i] &- 0x30 <= 9 { i &+= 1 }
            guard i > fracStart else { return false }
        }
        if i < count, (ptr[i] == 0x65 || ptr[i] == 0x45) { // 'e' / 'E'
            i &+= 1
            if i < count, (ptr[i] == 0x2B || ptr[i] == 0x2D) { i &+= 1 }
            let expStart = i
            while i < count, ptr[i] &- 0x30 <= 9 { i &+= 1 }
            guard i > expStart else { return false }
        }
        return true
    }
}
