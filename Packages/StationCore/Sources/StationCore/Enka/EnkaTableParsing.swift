import Foundation

enum EnkaTableFile: String, CaseIterable, Sendable {
    case avatars, weapons, equipments, property, locs
    case weaponLevel = "weapon_level"
    case weaponStar = "weapon_star"
    case equipmentLevel = "equipment_level"

    var fileName: String { "\(rawValue).json" }

    private static let rawGitHub: URL = {
        guard let url = URL(string: "https://raw.githubusercontent.com") else {
            preconditionFailure("Invalid static GitHub URL")
        }
        return url
    }()
    private static let docs = rawGitHub.appending(path: "EnkaNetwork/API-docs/master/store/zzz")
    private static let assets = rawGitHub.appending(path: "seriaati/enka-py-assets/main/data/zzz")

    var remoteURL: URL {
        switch self {
        case .avatars, .weapons, .equipments, .property, .locs:
            Self.docs.appending(path: fileName)
        case .weaponLevel, .weaponStar, .equipmentLevel:
            Self.assets.appending(path: fileName)
        }
    }
}

struct EnkaTablesUnreadable: Error, Hashable {
    let file: EnkaTableFile
}

extension EnkaTables {
    init(directory: URL) throws(EnkaTablesUnreadable) {
        var files: [EnkaTableFile: Data] = [:]
        for file in EnkaTableFile.allCases {
            guard let data = try? Data(contentsOf: directory.appending(path: file.fileName)) else {
                throw EnkaTablesUnreadable(file: file)
            }
            files[file] = data
        }
        try self.init(files: files)
    }

    init(files: [EnkaTableFile: Data]) throws(EnkaTablesUnreadable) {
        let decoder = JSONDecoder()
        let english = try Self.decode(WireLocs.self, .locs, files, decoder: decoder).english
        let name = { (key: String) in english[key] }

        let agents = try Self.decode(LossyIntKeyedMap<WireAgent>.self, .avatars, files, decoder: decoder).entries.compactMapKeysAndValues { id, row in
            row.agent(name: name).map { (AgentID(id), $0) }
        }
        let engines = try Self.decode(LossyIntKeyedMap<WireEngine>.self, .weapons, files, decoder: decoder).entries.compactMapKeysAndValues { id, row in
            row.engine(name: name).map { (id, $0) }
        }
        let equipments = try Self.decode(WireEquipments.self, .equipments, files, decoder: decoder)
        let discs = equipments.items.compactMapKeysAndValues { id, row in
            Rarity(enkaRarity: row.rarity).map { (id, Disc(rarity: $0, setID: row.suitID)) }
        }
        let discSets = equipments.suits.mapValues { row in
            DiscSet(name: name(row.nameKey),
                    bonus: row.setBonusProps.map { EnkaProperty(id: $0.key, value: $0.value) },
                    iconURL: row.icon.flatMap { path in
                        guard path.hasPrefix("/ui/zzz/"), !path.contains("..") else { return nil }
                        return CompanionURL.https("https://enka.network" + path)
                    })
        }
        let statNames = try Self.decode(LossyIntKeyedMap<WireProperty>.self, .property, files, decoder: decoder).entries.compactMapValues { name($0.nameKey) }
        let engineLevelRates = try Self.levelRates(Self.decode(WireItems<WireLevelRate>.self, .weaponLevel, files, decoder: decoder))
        let discLevelRates = try Self.levelRates(Self.decode(WireItems<WireLevelRate>.self, .equipmentLevel, files, decoder: decoder))
        var engineStars: [Rarity: [Int: EngineStar]] = [:]
        for row in try Self.decode(WireItems<WireStarRate>.self, .weaponStar, files, decoder: decoder).items {
            guard let rarity = Rarity(enkaRarity: row.rarity) else { continue }
            engineStars[rarity, default: [:]][row.breakLevel] = EngineStar(mainRate: row.starRate,
                                                                            secondaryRate: row.randRate)
        }

        guard !agents.isEmpty else { throw EnkaTablesUnreadable(file: .avatars) }
        for agent in agents.values {
            guard Self.fit(agent.baseProps.values),
                  agent.promotionProps.allSatisfy({ Self.fit($0.values) }),
                  agent.coreProps.allSatisfy({ Self.fit($0.values) }),
                  Self.fit(agent.growthProps.values, within: Self.largestGrowth) else {
                throw EnkaTablesUnreadable(file: .avatars)
            }
        }
        guard !engines.isEmpty else { throw EnkaTablesUnreadable(file: .weapons) }
        for engine in engines.values {
            guard (-Self.largestNumber...Self.largestNumber).contains(engine.main.value),
                  (-Self.largestNumber...Self.largestNumber).contains(engine.secondary.value) else {
                throw EnkaTablesUnreadable(file: .weapons)
            }
        }
        guard !discs.isEmpty else { throw EnkaTablesUnreadable(file: .equipments) }
        for set in discSets.values {
            for bonus in set.bonus {
                guard (-Self.largestNumber...Self.largestNumber).contains(bonus.value) else {
                    throw EnkaTablesUnreadable(file: .equipments)
                }
            }
        }
        guard !engineLevelRates.isEmpty, engineLevelRates.values.allSatisfy({ Self.fit($0.values) })
        else { throw EnkaTablesUnreadable(file: .weaponLevel) }
        guard !engineStars.isEmpty else { throw EnkaTablesUnreadable(file: .weaponStar) }
        for byLevel in engineStars.values {
            for star in byLevel.values {
                guard (-Self.largestNumber...Self.largestNumber).contains(star.mainRate),
                      (-Self.largestNumber...Self.largestNumber).contains(star.secondaryRate) else {
                    throw EnkaTablesUnreadable(file: .weaponStar)
                }
            }
        }
        guard !discLevelRates.isEmpty, discLevelRates.values.allSatisfy({ Self.fit($0.values) })
        else { throw EnkaTablesUnreadable(file: .equipmentLevel) }

        self.init(agents: agents, engines: engines, discs: discs, discSets: discSets,
                  engineLevelRates: engineLevelRates, engineStars: engineStars, discLevelRates: discLevelRates,
                  statNames: statNames)
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ file: EnkaTableFile,
                                             _ files: [EnkaTableFile: Data], decoder: JSONDecoder) throws(EnkaTablesUnreadable) -> T {
        guard let data = files[file], let value = try? decoder.decode(T.self, from: data) else {
            throw EnkaTablesUnreadable(file: file)
        }
        return value
    }

    private static func fit(_ numbers: some Sequence<Int>, within limit: Int = largestNumber) -> Bool {
        numbers.allSatisfy { (-limit...limit).contains($0) }
    }

    private static func levelRates(_ table: WireItems<WireLevelRate>) -> [Rarity: [Int: Int]] {
        var rates: [Rarity: [Int: Int]] = [:]
        for row in table.items {
            guard let rarity = Rarity(enkaRarity: row.rarity) else { continue }
            rates[rarity, default: [:]][row.level] = row.enhanceRate
        }
        return rates
    }
}

private extension Dictionary {
    func compactMapKeysAndValues<K: Hashable, V>(_ transform: (Key, Value) -> (K, V)?) -> [K: V] {
        Dictionary<K, V>(compactMap(transform), uniquingKeysWith: { first, _ in first })
    }
}

@inline(__always)
private func parseCanonicalIntKey(_ text: String) -> Int? {
    let utf8 = text.utf8
    guard let first = utf8.first else { return nil }
    var negative = false
    var value: UInt64 = 0
    var idx = utf8.startIndex
    let end = utf8.endIndex
    if first == 0x2D { // '-'
        negative = true
        idx = utf8.index(after: idx)
        guard idx < end else { return nil }
        let d0 = utf8[idx] &- 0x30
        guard d0 >= 1 && d0 <= 9 else { return nil } // no "-0" or leading zeros
        value = UInt64(d0)
        idx = utf8.index(after: idx)
    } else if first == 0x30 { // '0'
        idx = utf8.index(after: idx)
        return idx == end ? 0 : nil
    } else {
        let d0 = first &- 0x30
        guard d0 >= 1 && d0 <= 9 else { return nil }
        value = UInt64(d0)
        idx = utf8.index(after: idx)
    }
    while idx < end {
        let d = utf8[idx] &- 0x30
        guard d <= 9 else { return nil }
        let (mul, o1) = value.multipliedReportingOverflow(by: 10)
        let (add, o2) = mul.addingReportingOverflow(UInt64(d))
        guard !o1, !o2 else { return nil }
        value = add
        idx = utf8.index(after: idx)
    }
    if negative {
        if value == UInt64(Int.max) + 1 { return Int.min }
        guard value <= UInt64(Int.max) else { return nil }
        return -Int(value)
    }
    guard value <= UInt64(Int.max) else { return nil }
    return Int(value)
}

/// Decodes a JSON object keyed by integer strings while skipping non-integer metadata keys or
/// individually unrecognized future entries, preserving all valid rows.
private struct LossyIntKeyedMap<Value: Decodable>: Decodable {
    let entries: [Int: Value]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: StringCodingKey.self)
        var parsed: [Int: Value] = [:]
        parsed.reserveCapacity(container.allKeys.count)
        for key in container.allKeys {
            guard let id = parseCanonicalIntKey(key.stringValue) else { continue }
            if let value = try? container.decode(Value.self, forKey: key) {
                parsed[id] = value
            }
        }
        entries = parsed
    }
}

private struct LossyIntPropMap: Decodable {
    let values: [Int: Int]

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: StringCodingKey.self)
        var parsed: [Int: Int] = [:]
        parsed.reserveCapacity(container.allKeys.count)
        for key in container.allKeys {
            guard let id = parseCanonicalIntKey(key.stringValue) else { continue }
            parsed[id] = try container.decode(Int.self, forKey: key)
        }
        values = parsed
    }
}

private struct WireLocs: Decodable {
    let english: [String: String]

    private enum CodingKeys: String, CodingKey { case english = "en" }

    init(from decoder: Decoder) throws {
        let root = try decoder.container(keyedBy: CodingKeys.self)
        if let direct = try? root.decode([String: String].self, forKey: .english) {
            english = direct
            return
        }
        let en = try root.nestedContainer(keyedBy: StringCodingKey.self, forKey: .english)
        var map: [String: String] = [:]
        map.reserveCapacity(en.allKeys.count)
        for key in en.allKeys {
            if let text = try? en.decode(String.self, forKey: key) {
                map[key.stringValue] = text
            }
        }
        english = map
    }
}

private struct WireAgent: Decodable {
    let nameKey: String
    let professionType: String
    let elementTypes: [String]
    let baseProps: [Int: Int]
    let growthProps: [Int: Int]
    let promotionProps: [[Int: Int]]
    let coreEnhancementProps: [[Int: Int]]

    enum CodingKeys: String, CodingKey {
        case nameKey = "Name", professionType = "ProfessionType", elementTypes = "ElementTypes"
        case baseProps = "BaseProps", growthProps = "GrowthProps", promotionProps = "PromotionProps"
        case coreEnhancementProps = "CoreEnhancementProps"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        nameKey = try c.decode(String.self, forKey: .nameKey)
        professionType = try c.decode(String.self, forKey: .professionType)
        elementTypes = (try? c.decodeIfPresent([String].self, forKey: .elementTypes)) ?? []
        baseProps = try c.decode(LossyIntPropMap.self, forKey: .baseProps).values
        growthProps = try c.decode(LossyIntPropMap.self, forKey: .growthProps).values
        promotionProps = try c.decode([LossyIntPropMap].self, forKey: .promotionProps).map(\.values)
        coreEnhancementProps = try c.decode([LossyIntPropMap].self, forKey: .coreEnhancementProps).map(\.values)
    }

    func agent(name: (String) -> String?) -> EnkaTables.Agent? {
        guard promotionProps.count == StatCalculator.Progression.promotions.count,
              coreEnhancementProps.count == StatCalculator.Progression.coreEnhancements.count
        else { return nil }
        return EnkaTables.Agent(name: name(nameKey), specialty: Specialty(rawValue: professionType),
                                damageStats: elementTypes.compactMap(Self.damageStat),
                                baseProps: baseProps, growthProps: growthProps,
                                promotionProps: promotionProps, coreProps: coreEnhancementProps)
    }

    private static func damageStat(_ element: String) -> StatKind? {
        switch element {
        case "Physics": .physicalDMG
        case "Fire": .fireDMG
        case "Ice": .iceDMG
        case "Elec": .electricDMG
        case "Ether": .etherDMG
        case "Wind": .windDMG
        default: nil
        }
    }
}

private struct WireStat: Decodable {
    let propertyID: Int
    let propertyValue: Int

    enum CodingKeys: String, CodingKey { case propertyID = "PropertyId", propertyValue = "PropertyValue" }

    var property: EnkaProperty { EnkaProperty(id: propertyID, value: propertyValue) }
}

private struct WireEngine: Decodable {
    let nameKey: String
    let rarity: Int
    let mainStat: WireStat
    let secondaryStat: WireStat

    enum CodingKeys: String, CodingKey {
        case nameKey = "ItemName", rarity = "Rarity", mainStat = "MainStat", secondaryStat = "SecondaryStat"
    }

    func engine(name: (String) -> String?) -> EnkaTables.Engine? {
        Rarity(enkaRarity: rarity).map {
            EnkaTables.Engine(name: name(nameKey), rarity: $0, main: mainStat.property, secondary: secondaryStat.property)
        }
    }
}

private struct WireEquipments: Decodable {
    struct Item: Decodable {
        let rarity: Int
        let suitID: Int

        enum CodingKeys: String, CodingKey { case rarity = "Rarity", suitID = "SuitId" }
    }

    struct Suit: Decodable {
        let nameKey: String
        let setBonusProps: [Int: Int]
        let icon: String?

        enum CodingKeys: String, CodingKey { case nameKey = "Name", setBonusProps = "SetBonusProps", icon = "Icon" }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            nameKey = try c.decode(String.self, forKey: .nameKey)
            setBonusProps = try c.decodeIfPresent(LossyIntPropMap.self, forKey: .setBonusProps)?.values ?? [:]
            icon = try? c.decodeIfPresent(String.self, forKey: .icon)
        }
    }

    let items: [Int: Item]
    let suits: [Int: Suit]

    enum CodingKeys: String, CodingKey { case items = "Items", suits = "Suits" }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = try c.decode(LossyIntKeyedMap<Item>.self, forKey: .items).entries
        suits = try c.decode(LossyIntKeyedMap<Suit>.self, forKey: .suits).entries
    }
}

private struct WireProperty: Decodable {
    let nameKey: String

    enum CodingKeys: String, CodingKey { case nameKey = "Name" }
}

private struct WireItems<Row: Decodable>: Decodable {
    let items: [Row]

    enum CodingKeys: String, CodingKey { case items = "Items" }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard c.contains(.items) else {
            throw DecodingError.keyNotFound(CodingKeys.items,
                                            .init(codingPath: decoder.codingPath, debugDescription: "Missing Items"))
        }
        items = try c.lossyArray(Row.self, forKey: .items)
    }
}

private struct WireLevelRate: Decodable {
    let rarity: Int
    let level: Int
    let enhanceRate: Int

    enum CodingKeys: String, CodingKey { case rarity = "Rarity", level = "Level", enhanceRate = "EnhanceRate" }
}

private struct WireStarRate: Decodable {
    let rarity: Int
    let breakLevel: Int
    let starRate: Int
    let randRate: Int

    enum CodingKeys: String, CodingKey {
        case rarity = "Rarity", breakLevel = "BreakLevel", starRate = "StarRate", randRate = "RandRate"
    }
}
