import Foundation

public struct EnkaTables: Sendable {
    struct Agent: Sendable {
        let name: String?
        let specialty: Specialty
        let damageStats: [StatKind]
        let baseProps: [Int: Int]
        let growthProps: [Int: Int]
        let promotionProps: [[Int: Int]]
        let coreProps: [[Int: Int]]
    }

    struct Engine: Sendable {
        let name: String?
        let rarity: Rarity
        let main: EnkaProperty
        let secondary: EnkaProperty
    }

    struct Disc: Sendable {
        let rarity: Rarity
        let setID: Int
    }

    struct DiscSet: Sendable {
        let name: String?
        let bonus: [EnkaProperty]
        let iconURL: URL?
    }

    struct EngineStar: Sendable {
        let mainRate: Int
        let secondaryRate: Int
    }

    /// About ten times the largest numbers in the game's tables. No stat made from them overflows.
    static let largestNumber = 1_000_000
    static let largestGrowth = 10_000_000

    let agents: [AgentID: Agent]
    let engines: [Int: Engine]
    let discs: [Int: Disc]
    let discSets: [Int: DiscSet]
    let engineLevelRates: [Rarity: [Int: Int]]
    let engineStars: [Rarity: [Int: EngineStar]]
    let discLevelRates: [Rarity: [Int: Int]]
    let statNames: [Int: String]
    let twoPieceStats: [Int: StatKind]
    private let engineBaseATKRanges: [Int: ClosedRange<Int>]

    init(agents: [AgentID: Agent], engines: [Int: Engine], discs: [Int: Disc], discSets: [Int: DiscSet],
         engineLevelRates: [Rarity: [Int: Int]], engineStars: [Rarity: [Int: EngineStar]],
         discLevelRates: [Rarity: [Int: Int]], statNames: [Int: String]) {
        self.agents = agents
        self.engines = engines
        self.discs = discs
        self.discSets = discSets
        self.engineLevelRates = engineLevelRates
        self.engineStars = engineStars
        self.discLevelRates = discLevelRates
        self.statNames = statNames
        twoPieceStats = discSets.compactMapValues { set in set.bonus.first.flatMap { StatKind(propertyID: $0.id) } }

        var ranges: [Int: ClosedRange<Int>] = [:]
        ranges.reserveCapacity(engines.count)
        for (id, row) in engines {
            if let levelRate = engineLevelRates[row.rarity]?[60],
               let star = engineStars[row.rarity]?[5],
               let maximum = Self.scaled(row.main.value, rate: levelRate, bonus: star.mainRate),
               Self.scaled(row.secondary.value, rate: star.secondaryRate) != nil,
               row.main.value <= maximum {
                ranges[id] = row.main.value...maximum
            }
        }
        engineBaseATKRanges = ranges
    }

    public func agentName(_ id: AgentID) -> String? { agents[id]?.name }

    public func engineName(id: Int) -> String? { engines[id]?.name }

    public func discSetName(id: Int) -> String? { discSets[id]?.name }

    public func discSetIconURL(id: Int) -> URL? { discSets[id]?.iconURL ?? Self.bundled.discSets[id]?.iconURL }

    public func statName(propertyID: Int) -> String? { statNames[propertyID] }

    public func engineMaxLevelStats(id: Int) -> (baseATK: Int, secondary: StatAmount?)? {
        guard let row = engines[id],
              let levelRate = engineLevelRates[row.rarity]?[60],
              let star = engineStars[row.rarity]?[5],
              let main = Self.scaled(row.main.value, rate: levelRate, bonus: star.mainRate),
              let secondary = Self.scaled(row.secondary.value, rate: star.secondaryRate)
        else { return nil }
        return (main, StatKind(propertyID: row.secondary.id).map { stat in
            StatAmount(stat, stat.value(fromRaw: Double(secondary)))
        })
    }

    @inline(__always)
    func engineBaseATK(id: Int) -> ClosedRange<Int>? {
        engineBaseATKRanges[id]
    }

    @inline(__always)
    func engineStatPair(_ engine: EquippedEngine) -> (main: EnkaProperty, secondary: EnkaProperty)? {
        guard let row = engines[engine.id],
              let levelRate = engineLevelRates[row.rarity]?[engine.level],
              let star = engineStars[row.rarity]?[engine.modification],
              let main = Self.scaled(row.main.value, rate: levelRate, bonus: star.mainRate),
              let secondary = Self.scaled(row.secondary.value, rate: star.secondaryRate)
        else { return nil }
        return (EnkaProperty(id: row.main.id, value: main), EnkaProperty(id: row.secondary.id, value: secondary))
    }

    func engineStats(_ engine: EquippedEngine) -> [EnkaProperty]? {
        guard let pair = engineStatPair(engine) else { return nil }
        return [pair.main, pair.secondary]
    }

    func discMainValue(base: Int, rarity: Rarity, level: Int) -> Int? {
        discLevelRates[rarity]?[level].flatMap { Self.scaled(base, rate: $0) }
    }

    private static func scaled(_ base: Int, rate: Int, bonus: Int = 0) -> Int? {
        let (level, levelOverflow) = 10_000.addingReportingOverflow(rate)
        let (factor, bonusOverflow) = level.addingReportingOverflow(bonus)
        let (product, productOverflow) = base.multipliedReportingOverflow(by: factor)
        guard !levelOverflow, !bonusOverflow, !productOverflow else { return nil }
        return product / 10_000
    }
}

struct EnkaProperty: Hashable, Sendable {
    let id: Int
    let value: Int
}

extension Rarity {
    init?(enkaRarity: Int) {
        switch enkaRarity {
        case 4: self = .s
        case 3: self = .a
        case 2: self = .b
        default: return nil
        }
    }
}
