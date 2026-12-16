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

    public func agentName(_ id: AgentID) -> String? { agents[id]?.name }

    public func engineName(id: Int) -> String? { engines[id]?.name }

    public func discSetName(id: Int) -> String? { discSets[id]?.name }

    public func discSetIconURL(id: Int) -> URL? { discSets[id]?.iconURL ?? Self.bundled.discSets[id]?.iconURL }

    var twoPieceStats: [Int: StatKind] {
        discSets.compactMapValues { set in set.bonus.first.flatMap { StatKind(propertyID: $0.id) } }
    }

    public func statName(propertyID: Int) -> String? { statNames[propertyID] }

    public func engineMaxLevelStats(id: Int) -> (baseATK: Int, secondary: StatAmount?)? {
        let maxLevel = EquippedEngine(id: id, rarity: nil, level: 60, modification: 5, refinement: 1)
        guard let stats = engineStats(maxLevel), stats.count == 2 else { return nil }
        let secondary = stats[1]
        return (stats[0].value, StatKind(propertyID: secondary.id).map { stat in
            StatAmount(stat, stat.value(fromRaw: Double(secondary.value)))
        })
    }

    func engineBaseATK(id: Int) -> ClosedRange<Int>? {
        guard let minimum = engines[id]?.main.value, let maximum = engineMaxLevelStats(id: id)?.baseATK,
              minimum <= maximum else { return nil }
        return minimum...maximum
    }

    func engineStats(_ engine: EquippedEngine) -> [EnkaProperty]? {
        guard let row = engines[engine.id],
              let levelRate = engineLevelRates[row.rarity]?[engine.level],
              let star = engineStars[row.rarity]?[engine.modification]
        else { return nil }
        return [
            EnkaProperty(id: row.main.id, value: row.main.value * (10_000 + levelRate + star.mainRate) / 10_000),
            EnkaProperty(id: row.secondary.id, value: row.secondary.value * (10_000 + star.secondaryRate) / 10_000),
        ]
    }

    func discMainValue(base: Int, rarity: Rarity, level: Int) -> Int? {
        discLevelRates[rarity]?[level].map { base * (10_000 + $0) / 10_000 }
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
