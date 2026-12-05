import Foundation

public enum StatKind: String, Codable, CaseIterable, CodingKeyRepresentable, Sendable {
    case hp, hpPercent, flatHP
    case atk, atkPercent, flatATK
    case def, defPercent, flatDEF
    case impact, impactPercent
    case critRate, critDMG
    case pen, penRatio
    case anomalyProficiency
    case anomalyMastery, anomalyMasteryPercent
    case energyRegen, energyRegenPercent
    case physicalDMG, fireDMG, iceDMG, electricDMG, etherDMG
    case sheerForce
    case windDMG

    public init?(propertyID: Int) {
        guard let kind = Self.byPropertyID[propertyID] else { return nil }
        self = kind
    }

    public var propertyIDs: [Int] {
        switch self {
        case .hp: [11101]
        case .hpPercent: [11102]
        case .flatHP: [11103]
        case .atk: [12101]
        case .atkPercent: [12102]
        case .flatATK: [12103]
        case .def: [13101]
        case .defPercent: [13102]
        case .flatDEF: [13103]
        case .impact: [12201]
        case .impactPercent: [12202]
        case .critRate: [20101, 20103]
        case .critDMG: [21101, 21103]
        case .penRatio: [23101, 23103]
        case .pen: [23201, 23203]
        case .energyRegen: [30501, 30503]
        case .energyRegenPercent: [30502]
        case .anomalyProficiency: [31201, 31203]
        case .anomalyMastery: [31401, 31403]
        case .anomalyMasteryPercent: [31402]
        case .physicalDMG: [31501, 31503]
        case .fireDMG: [31601, 31603]
        case .iceDMG: [31701, 31703]
        case .electricDMG: [31801, 31803]
        case .etherDMG: [31901, 31903]
        case .sheerForce: [12301, 12303]
        case .windDMG: [32301, 32303]
        }
    }

    public var isPercent: Bool {
        switch self {
        case .hpPercent, .atkPercent, .defPercent, .impactPercent, .critRate, .critDMG, .penRatio,
             .anomalyMasteryPercent, .energyRegenPercent, .physicalDMG, .fireDMG, .iceDMG, .electricDMG, .etherDMG,
             .windDMG:
            true
        default:
            false
        }
    }

    public func value(fromRaw raw: Double) -> Double {
        isPercent || self == .energyRegen ? raw / 100 : raw
    }

    private static let byPropertyID: [Int: StatKind] = Dictionary(
        uniqueKeysWithValues: allCases.flatMap { kind in kind.propertyIDs.map { ($0, kind) } })
}

public struct StatAmount: Hashable, Codable, Sendable {
    public let stat: StatKind
    public let value: Double

    public init(_ stat: StatKind, _ value: Double) {
        self.stat = stat
        self.value = value
    }
}

public typealias StatSheet = [StatKind: Double]
