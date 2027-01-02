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
        let english = try Self.parseLocs(files)
        let name = { (key: String) in english[key] }

        let agents = try Self.parseAgents(files, name: name)
        let engines = try Self.parseEngines(files, name: name)
        let (discs, discSets) = try Self.parseEquipments(files, name: name)
        let statNames = try Self.parseProperties(files, name: name)
        let engineLevelRates = try Self.parseLevelRates(.weaponLevel, files)
        let discLevelRates = try Self.parseLevelRates(.equipmentLevel, files)
        let engineStars = try Self.parseEngineStars(files)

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

    private static func jsonObject(_ file: EnkaTableFile, _ files: [EnkaTableFile: Data]) throws(EnkaTablesUnreadable) -> [String: Any] {
        guard let data = files[file] else { throw EnkaTablesUnreadable(file: file) }
        if !mayContainDecimalNumbers(data), let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return root
        }
        // Decode individual fields when conversion to NSNumber could round a rate or one bad value rejects the file.
        guard let fields = try? JSONDecoder().decode([String: TableField].self, from: data) else {
            throw EnkaTablesUnreadable(file: file)
        }
        return fields.mapValues(\.value)
    }

    // Skip JSON string literals so asset paths ("...01.png") and localized text ("1.5", "1er") stay on the fast
    // JSONSerialization path; only unquoted decimals/exponents select the strict TableField fallback.
    private static func mayContainDecimalNumbers(_ data: Data) -> Bool {
        data.withUnsafeBytes { bytes in
            var inString = false
            var escaped = false
            var prevDigit = false
            for b in bytes {
                if inString {
                    if escaped {
                        escaped = false
                    } else if b == 0x5C { // '\'
                        escaped = true
                    } else if b == 0x22 { // '"'
                        inString = false
                        prevDigit = false
                    }
                } else if b == 0x22 { // '"'
                    inString = true
                    prevDigit = false
                } else {
                    if prevDigit && (b == 0x2E || b == 0x65 || b == 0x45) { // '.', 'e', 'E'
                        return true
                    }
                    prevDigit = (b &- 0x30) <= 9
                }
            }
            return false
        }
    }

    private struct TableField: Decodable {
        let value: Any

        init(from decoder: Decoder) throws {
            let field = try decoder.singleValueContainer()
            if field.decodeNil() {
                value = NSNull()
            } else if let integer = try? field.decode(Int.self) {
                value = integer
            } else if let text = try? field.decode(String.self) {
                value = text
            } else if let object = try? field.decode([String: Self].self) {
                value = object.mapValues(\.value)
            } else if let array = try? field.decode([Self].self) {
                value = array.map(\.value)
            } else {
                value = Optional<Int>.none as Any
            }
        }
    }

    @inline(__always)
    private static func strictInt(_ raw: Any?) -> Int? {
        guard let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        return Int(exactly: number)
    }

    private static func parseIntPropMap(_ raw: Any?) -> [Int: Int]? {
        guard let dict = raw as? [String: Any] else { return nil }
        var result: [Int: Int] = [:]
        result.reserveCapacity(dict.count)
        for (key, value) in dict {
            guard let id = parseCanonicalIntKey(key) else { continue }
            guard let intValue = strictInt(value) else { return nil }
            result[id] = intValue
        }
        return result
    }

    private static func parseLocs(_ files: [EnkaTableFile: Data]) throws(EnkaTablesUnreadable) -> [String: String] {
        if let data = files[.locs], let fast = FastEnkaTablesParser.parseLocs(data) {
            return fast
        }
        let root = try jsonObject(.locs, files)
        guard let rawEN = root["en"] as? [String: Any] else { throw EnkaTablesUnreadable(file: .locs) }
        var map: [String: String] = [:]
        map.reserveCapacity(rawEN.count)
        for (key, value) in rawEN {
            if let text = value as? String {
                map[key] = text
            }
        }
        return map
    }

    private static func parseAgents(_ files: [EnkaTableFile: Data], name: (String) -> String?)
        throws(EnkaTablesUnreadable) -> [AgentID: Agent] {
        if let data = files[.avatars], let fast = FastEnkaTablesParser.parseAgents(data, name: name) {
            return fast
        }
        let root = try jsonObject(.avatars, files)
        let expectedPromotions = StatCalculator.Progression.promotions.count
        let expectedCores = StatCalculator.Progression.coreEnhancements.count
        var agents: [AgentID: Agent] = [:]
        agents.reserveCapacity(root.count)
        for (key, value) in root {
            guard let id = parseCanonicalIntKey(key),
                  let dict = value as? [String: Any],
                  let nameKey = dict["Name"] as? String,
                  let professionType = dict["ProfessionType"] as? String,
                  let baseProps = parseIntPropMap(dict["BaseProps"]),
                  let growthProps = parseIntPropMap(dict["GrowthProps"]),
                  let rawPromotions = dict["PromotionProps"] as? [Any],
                  rawPromotions.count == expectedPromotions,
                  let rawCores = dict["CoreEnhancementProps"] as? [Any],
                  rawCores.count == expectedCores
            else { continue }

            var promotionProps: [[Int: Int]] = []
            promotionProps.reserveCapacity(expectedPromotions)
            var valid = true
            for entry in rawPromotions {
                guard let parsed = parseIntPropMap(entry) else { valid = false; break }
                promotionProps.append(parsed)
            }
            guard valid else { continue }

            var coreProps: [[Int: Int]] = []
            coreProps.reserveCapacity(expectedCores)
            for entry in rawCores {
                guard let parsed = parseIntPropMap(entry) else { valid = false; break }
                coreProps.append(parsed)
            }
            guard valid else { continue }

            let elementTypes = (dict["ElementTypes"] as? [String]) ?? []
            var damageStats: [StatKind] = []
            damageStats.reserveCapacity(elementTypes.count)
            for element in elementTypes {
                if let stat = Self.damageStat(element) { damageStats.append(stat) }
            }
            agents[AgentID(id)] = Agent(name: name(nameKey), specialty: Specialty(rawValue: professionType),
                                        damageStats: damageStats, baseProps: baseProps, growthProps: growthProps,
                                        promotionProps: promotionProps, coreProps: coreProps)
        }
        return agents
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

    private static func parseStat(_ raw: Any?) -> EnkaProperty? {
        guard let dict = raw as? [String: Any],
              let propID = strictInt(dict["PropertyId"]),
              let propVal = strictInt(dict["PropertyValue"])
        else { return nil }
        return EnkaProperty(id: propID, value: propVal)
    }

    private static func parseEngines(_ files: [EnkaTableFile: Data], name: (String) -> String?)
        throws(EnkaTablesUnreadable) -> [Int: Engine] {
        if let data = files[.weapons], let fast = FastEnkaTablesParser.parseEngines(data, name: name) {
            return fast
        }
        let root = try jsonObject(.weapons, files)
        var engines: [Int: Engine] = [:]
        engines.reserveCapacity(root.count)
        for (key, value) in root {
            guard let id = parseCanonicalIntKey(key),
                  let dict = value as? [String: Any],
                  let nameKey = dict["ItemName"] as? String,
                  let rarityRaw = strictInt(dict["Rarity"]),
                  let rarity = Rarity(enkaRarity: rarityRaw),
                  let main = parseStat(dict["MainStat"]),
                  let secondary = parseStat(dict["SecondaryStat"])
            else { continue }
            engines[id] = Engine(name: name(nameKey), rarity: rarity, main: main, secondary: secondary)
        }
        return engines
    }

    private static func parseEquipments(_ files: [EnkaTableFile: Data], name: (String) -> String?)
        throws(EnkaTablesUnreadable) -> ([Int: Disc], [Int: DiscSet]) {
        if let data = files[.equipments], let fast = FastEnkaTablesParser.parseEquipments(data, name: name) {
            return fast
        }
        let root = try jsonObject(.equipments, files)
        guard let rawItems = root["Items"] as? [String: Any],
              let rawSuits = root["Suits"] as? [String: Any]
        else {
            throw EnkaTablesUnreadable(file: .equipments)
        }
        var discs: [Int: Disc] = [:]
        discs.reserveCapacity(rawItems.count)
        for (key, value) in rawItems {
            guard let id = parseCanonicalIntKey(key),
                  let dict = value as? [String: Any],
                  let rarityRaw = strictInt(dict["Rarity"]),
                  let rarity = Rarity(enkaRarity: rarityRaw),
                  let suitID = strictInt(dict["SuitId"])
            else { continue }
            discs[id] = Disc(rarity: rarity, setID: suitID)
        }

        var discSets: [Int: DiscSet] = [:]
        discSets.reserveCapacity(rawSuits.count)
        for (key, value) in rawSuits {
            guard let id = parseCanonicalIntKey(key),
                  let dict = value as? [String: Any],
                  let nameKey = dict["Name"] as? String
            else { continue }
            let bonusProps: [Int: Int]
            if let rawBonus = dict["SetBonusProps"], !(rawBonus is NSNull) {
                guard let parsed = parseIntPropMap(rawBonus) else { continue }
                bonusProps = parsed
            } else {
                bonusProps = [:]
            }
            let iconURL: URL?
            if let path = dict["Icon"] as? String, path.hasPrefix("/ui/zzz/"), !path.contains("..") {
                iconURL = CompanionURL.https("https://enka.network" + path)
            } else {
                iconURL = nil
            }
            var bonus: [EnkaProperty] = []
            bonus.reserveCapacity(bonusProps.count)
            for (propID, propVal) in bonusProps {
                bonus.append(EnkaProperty(id: propID, value: propVal))
            }
            discSets[id] = DiscSet(name: name(nameKey), bonus: bonus, iconURL: iconURL)
        }
        return (discs, discSets)
    }

    private static func parseProperties(_ files: [EnkaTableFile: Data], name: (String) -> String?)
        throws(EnkaTablesUnreadable) -> [Int: String] {
        if let data = files[.property], let fast = FastEnkaTablesParser.parseProperties(data, name: name) {
            return fast
        }
        let root = try jsonObject(.property, files)
        var statNames: [Int: String] = [:]
        statNames.reserveCapacity(root.count)
        for (key, value) in root {
            guard let id = parseCanonicalIntKey(key),
                  let dict = value as? [String: Any],
                  let nameKey = dict["Name"] as? String,
                  let resolved = name(nameKey)
            else { continue }
            statNames[id] = resolved
        }
        return statNames
    }

    private static func parseLevelRates(_ file: EnkaTableFile, _ files: [EnkaTableFile: Data])
        throws(EnkaTablesUnreadable) -> [Rarity: [Int: Int]] {
        if let data = files[file], let fast = FastEnkaTablesParser.parseLevelRates(data) {
            return fast
        }
        let root = try jsonObject(file, files)
        guard let rawItems = root["Items"] as? [Any] else { throw EnkaTablesUnreadable(file: file) }
        var rates: [Rarity: [Int: Int]] = [:]
        for entry in rawItems {
            guard let dict = entry as? [String: Any],
                  let rarityRaw = strictInt(dict["Rarity"]),
                  let rarity = Rarity(enkaRarity: rarityRaw),
                  let level = strictInt(dict["Level"]),
                  let enhanceRate = strictInt(dict["EnhanceRate"])
            else { continue }
            rates[rarity, default: [:]][level] = enhanceRate
        }
        return rates
    }

    private static func parseEngineStars(_ files: [EnkaTableFile: Data])
        throws(EnkaTablesUnreadable) -> [Rarity: [Int: EngineStar]] {
        if let data = files[.weaponStar], let fast = FastEnkaTablesParser.parseEngineStars(data) {
            return fast
        }
        let root = try jsonObject(.weaponStar, files)
        guard let rawItems = root["Items"] as? [Any] else { throw EnkaTablesUnreadable(file: .weaponStar) }
        var engineStars: [Rarity: [Int: EngineStar]] = [:]
        for entry in rawItems {
            guard let dict = entry as? [String: Any],
                  let rarityRaw = strictInt(dict["Rarity"]),
                  let rarity = Rarity(enkaRarity: rarityRaw),
                  let breakLevel = strictInt(dict["BreakLevel"]),
                  let starRate = strictInt(dict["StarRate"]),
                  let randRate = strictInt(dict["RandRate"])
            else { continue }
            engineStars[rarity, default: [:]][breakLevel] = EngineStar(mainRate: starRate, secondaryRate: randRate)
        }
        return engineStars
    }

    private static func fit(_ numbers: some Sequence<Int>, within limit: Int = largestNumber) -> Bool {
        numbers.allSatisfy { (-limit...limit).contains($0) }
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
