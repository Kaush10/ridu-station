import Foundation

enum EnkaTableFile: String, CaseIterable, Sendable {
    case avatars, weapons, equipments, property, locs
    case weaponLevel = "weapon_level"
    case weaponStar = "weapon_star"
    case equipmentLevel = "equipment_level"

    var fileName: String { "\(rawValue).json" }

    var remoteURL: URL {
        switch self {
        case .avatars, .weapons, .equipments, .property, .locs:
            URL(string: "https://raw.githubusercontent.com/EnkaNetwork/API-docs/master/store/zzz/\(fileName)")!
        case .weaponLevel, .weaponStar, .equipmentLevel:
            URL(string: "https://raw.githubusercontent.com/seriaati/enka-py-assets/main/data/zzz/\(fileName)")!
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
        let english = try Self.decode(WireLocs.self, .locs, files).english
        let name = { (key: String) in english[key] }

        let agents = try Self.decode([Int: WireAgent].self, .avatars, files).compactMapKeysAndValues { id, row in
            row.agent(name: name).map { (AgentID(id), $0) }
        }
        let engines = try Self.decode([Int: WireEngine].self, .weapons, files).compactMapKeysAndValues { id, row in
            row.engine(name: name).map { (id, $0) }
        }
        let equipments = try Self.decode(WireEquipments.self, .equipments, files)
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
        let statNames = try Self.decode([Int: WireProperty].self, .property, files).compactMapValues { name($0.nameKey) }
        let engineLevelRates = try Self.levelRates(Self.decode(WireItems<WireLevelRate>.self, .weaponLevel, files))
        let discLevelRates = try Self.levelRates(Self.decode(WireItems<WireLevelRate>.self, .equipmentLevel, files))
        var engineStars: [Rarity: [Int: EngineStar]] = [:]
        for row in try Self.decode(WireItems<WireStarRate>.self, .weaponStar, files).items {
            guard let rarity = Rarity(enkaRarity: row.rarity) else { continue }
            engineStars[rarity, default: [:]][row.breakLevel] = EngineStar(mainRate: row.starRate,
                                                                            secondaryRate: row.randRate)
        }

        guard !agents.isEmpty, agents.values.allSatisfy({ agent in
            Self.fit(([agent.baseProps] + agent.promotionProps + agent.coreProps).flatMap(\.values))
                && Self.fit(agent.growthProps.values, within: Self.largestGrowth)
        }) else { throw EnkaTablesUnreadable(file: .avatars) }
        guard !engines.isEmpty, Self.fit(engines.values.flatMap { [$0.main.value, $0.secondary.value] })
        else { throw EnkaTablesUnreadable(file: .weapons) }
        guard !discs.isEmpty, Self.fit(discSets.values.flatMap { $0.bonus.map(\.value) })
        else { throw EnkaTablesUnreadable(file: .equipments) }
        guard !engineLevelRates.isEmpty, Self.fit(engineLevelRates.values.flatMap(\.values))
        else { throw EnkaTablesUnreadable(file: .weaponLevel) }
        guard !engineStars.isEmpty,
              Self.fit(engineStars.values.flatMap(\.values).flatMap { [$0.mainRate, $0.secondaryRate] })
        else { throw EnkaTablesUnreadable(file: .weaponStar) }
        guard !discLevelRates.isEmpty, Self.fit(discLevelRates.values.flatMap(\.values))
        else { throw EnkaTablesUnreadable(file: .equipmentLevel) }

        self.init(agents: agents, engines: engines, discs: discs, discSets: discSets,
                  engineLevelRates: engineLevelRates, engineStars: engineStars, discLevelRates: discLevelRates,
                  statNames: statNames)
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ file: EnkaTableFile,
                                             _ files: [EnkaTableFile: Data]) throws(EnkaTablesUnreadable) -> T {
        guard let data = files[file], let value = try? JSONDecoder().decode(T.self, from: data) else {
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

private struct WireLocs: Decodable {
    let english: [String: String]

    enum CodingKeys: String, CodingKey { case english = "en" }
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
    }

    let items: [Int: Item]
    let suits: [Int: Suit]

    enum CodingKeys: String, CodingKey { case items = "Items", suits = "Suits" }
}

private struct WireProperty: Decodable {
    let nameKey: String

    enum CodingKeys: String, CodingKey { case nameKey = "Name" }
}

private struct WireItems<Row: Decodable>: Decodable {
    let items: [Row]

    enum CodingKeys: String, CodingKey { case items = "Items" }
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
