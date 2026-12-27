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

    @inline(__always)
    public init?(propertyID: Int) {
        switch propertyID {
        case 11101: self = .hp
        case 11102: self = .hpPercent
        case 11103: self = .flatHP
        case 12101: self = .atk
        case 12102: self = .atkPercent
        case 12103: self = .flatATK
        case 13101: self = .def
        case 13102: self = .defPercent
        case 13103: self = .flatDEF
        case 12201: self = .impact
        case 12202: self = .impactPercent
        case 20101, 20103: self = .critRate
        case 21101, 21103: self = .critDMG
        case 23101, 23103: self = .penRatio
        case 23201, 23203: self = .pen
        case 30501, 30503: self = .energyRegen
        case 30502: self = .energyRegenPercent
        case 31201, 31203: self = .anomalyProficiency
        case 31401, 31403: self = .anomalyMastery
        case 31402: self = .anomalyMasteryPercent
        case 31501, 31503: self = .physicalDMG
        case 31601, 31603: self = .fireDMG
        case 31701, 31703: self = .iceDMG
        case 31801, 31803: self = .electricDMG
        case 31901, 31903: self = .etherDMG
        case 12301, 12303: self = .sheerForce
        case 32301, 32303: self = .windDMG
        default: return nil
        }
    }

    @inline(__always)
    var bitIndex: Int {
        switch self {
        case .hp: 0
        case .hpPercent: 1
        case .flatHP: 2
        case .atk: 3
        case .atkPercent: 4
        case .flatATK: 5
        case .def: 6
        case .defPercent: 7
        case .flatDEF: 8
        case .impact: 9
        case .impactPercent: 10
        case .critRate: 11
        case .critDMG: 12
        case .pen: 13
        case .penRatio: 14
        case .anomalyProficiency: 15
        case .anomalyMastery: 16
        case .anomalyMasteryPercent: 17
        case .energyRegen: 18
        case .energyRegenPercent: 19
        case .physicalDMG: 20
        case .fireDMG: 21
        case .iceDMG: 22
        case .electricDMG: 23
        case .etherDMG: 24
        case .sheerForce: 25
        case .windDMG: 26
        }
    }

    @inline(__always)
    var bitMask: UInt32 { 1 &<< UInt32(bitIndex) }

    /// Lexicographical rank matching `rawValue < other.rawValue` without String comparisons.
    @inline(__always)
    var rawValueOrder: Int {
        switch self {
        case .anomalyMastery: 0
        case .anomalyMasteryPercent: 1
        case .anomalyProficiency: 2
        case .atk: 3
        case .atkPercent: 4
        case .critDMG: 5
        case .critRate: 6
        case .def: 7
        case .defPercent: 8
        case .electricDMG: 9
        case .energyRegen: 10
        case .energyRegenPercent: 11
        case .etherDMG: 12
        case .fireDMG: 13
        case .flatATK: 14
        case .flatDEF: 15
        case .flatHP: 16
        case .hp: 17
        case .hpPercent: 18
        case .iceDMG: 19
        case .impact: 20
        case .impactPercent: 21
        case .pen: 22
        case .penRatio: 23
        case .physicalDMG: 24
        case .sheerForce: 25
        case .windDMG: 26
        }
    }

    @inline(__always)
    var rawValueStaticUTF8: StaticString {
        switch self {
        case .hp: "hp"
        case .hpPercent: "hpPercent"
        case .flatHP: "flatHP"
        case .atk: "atk"
        case .atkPercent: "atkPercent"
        case .flatATK: "flatATK"
        case .def: "def"
        case .defPercent: "defPercent"
        case .flatDEF: "flatDEF"
        case .impact: "impact"
        case .impactPercent: "impactPercent"
        case .critRate: "critRate"
        case .critDMG: "critDMG"
        case .pen: "pen"
        case .penRatio: "penRatio"
        case .anomalyProficiency: "anomalyProficiency"
        case .anomalyMastery: "anomalyMastery"
        case .anomalyMasteryPercent: "anomalyMasteryPercent"
        case .energyRegen: "energyRegen"
        case .energyRegenPercent: "energyRegenPercent"
        case .physicalDMG: "physicalDMG"
        case .fireDMG: "fireDMG"
        case .iceDMG: "iceDMG"
        case .electricDMG: "electricDMG"
        case .etherDMG: "etherDMG"
        case .sheerForce: "sheerForce"
        case .windDMG: "windDMG"
        }
    }

    @inline(__always)
    public func hash(into hasher: inout Hasher) {
        hasher.combine(bitIndex)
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
