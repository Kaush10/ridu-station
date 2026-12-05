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
    }

    struct EngineStar: Sendable {
        let mainRate: Int
        let secondaryRate: Int
    }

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

    var twoPieceStats: [Int: StatKind] {
        discSets.compactMapValues { set in set.bonus.first.flatMap { StatKind(propertyID: $0.id) } }
    }

    public func statName(propertyID: Int) -> String? { statNames[propertyID] }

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
