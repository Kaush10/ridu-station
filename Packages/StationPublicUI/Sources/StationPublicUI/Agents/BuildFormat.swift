import Foundation
import StationCore

enum BuildFormat {
    static func statName(_ stat: StatKind) -> String {
        switch stat {
        case .hp, .flatHP: "HP"
        case .hpPercent: "HP%"
        case .atk, .flatATK: "ATK"
        case .atkPercent: "ATK%"
        case .def, .flatDEF: "DEF"
        case .defPercent: "DEF%"
        case .impact: "Impact"
        case .impactPercent: "Impact%"
        case .critRate: "CRIT Rate"
        case .critDMG: "CRIT DMG"
        case .pen: "PEN"
        case .penRatio: "PEN Ratio"
        case .anomalyProficiency: "Anomaly Prof."
        case .anomalyMastery: "Anomaly Mastery"
        case .anomalyMasteryPercent: "Anomaly Mastery%"
        case .energyRegen: "Energy Regen"
        case .energyRegenPercent: "Energy Regen%"
        case .physicalDMG: "Physical DMG"
        case .fireDMG: "Fire DMG"
        case .iceDMG: "Ice DMG"
        case .electricDMG: "Electric DMG"
        case .etherDMG: "Ether DMG"
        case .windDMG: "Wind DMG"
        case .sheerForce: "Sheer Force"
        }
    }

    static func mainName(_ stat: StatKind) -> String {
        switch stat {
        case .hp, .flatHP, .hpPercent: "HP"
        case .atk, .flatATK, .atkPercent: "ATK"
        case .def, .flatDEF, .defPercent: "DEF"
        case .impact, .impactPercent: "Impact"
        case .critRate: "CRIT Rate"
        case .critDMG: "CRIT DMG"
        case .pen: "PEN"
        case .penRatio: "PEN Ratio"
        case .anomalyProficiency: "Anomaly Prof."
        case .anomalyMastery, .anomalyMasteryPercent: "Anomaly Mastery"
        case .energyRegen, .energyRegenPercent: "Energy Regen"
        case .physicalDMG: "Physical DMG"
        case .fireDMG: "Fire DMG"
        case .iceDMG: "Ice DMG"
        case .electricDMG: "Electric DMG"
        case .etherDMG: "Ether DMG"
        case .windDMG: "Wind DMG"
        case .sheerForce: "Sheer Force"
        }
    }

    private static let energyRegenStyle = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(1...2))
    private static let groupedWholeStyle = FloatingPointFormatStyle<Double>.number.grouping(.automatic)
    private static let wholeNumberStyle = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0))

    static func amount(_ amount: StatAmount) -> String {
        value(amount.value, stat: amount.stat)
    }

    /// Percent stats read to one decimal, Energy Regen to one or two (2.88 stays, 3 reads 3.0), the rest grouped whole.
    static func value(_ value: Double, stat: StatKind) -> String {
        if stat.isPercent { return "\(GradingFormat.oneDecimal(value))%" }
        if stat == .energyRegen { return value.formatted(Self.energyRegenStyle) }
        return value.rounded().formatted(Self.groupedWholeStyle)
    }

    static func bonus(_ amount: StatAmount) -> String {
        let value = amount.value.rounded() == amount.value ? GradingFormat.whole(amount.value) : GradingFormat.oneDecimal(amount.value)
        return "\(mainName(amount.stat)) +\(value)\(amount.stat.isPercent ? "%" : "")"
    }

    static func line(_ line: BuildBoard.Line) -> String {
        line.stat.isPercent ? "\(GradingFormat.oneDecimal(line.value))%" : "+\(Int(line.value.rounded()))"
    }

    static func ordered(_ stats: Set<StatKind>) -> [StatKind] {
        StatKind.allCases.filter(stats.contains)
    }

    static func precision(_ precision: RollPrecision) -> String {
        switch precision {
        case .exactEnka: "Enka · exact rolls"
        case .inferredFixedStep: "HoYoLAB · counted rolls"
        case .ungradedHoYoLABOnly: "HoYoLAB · ungraded"
        }
    }

    static func skill(_ kind: SkillKind) -> String {
        switch kind {
        case .basic: "Basic"
        case .dodge: "Dodge"
        case .assist: "Assist"
        case .special: "Special"
        case .chain: "Chain"
        case .core: "Core"
        }
    }

    /// Core skill levels read 1–7; the game names the six upgrades A–F.
    static func core(_ level: Int?) -> String {
        guard let level, level > 1 else { return "none" }
        return String(UnicodeScalar(UInt8(64 + min(level - 1, 6))))
    }

    static func rolls(_ value: Double) -> String { GradingFormat.oneDecimal(value) }

    /// A disc's rolls over its ceiling, never reading above 100%.
    static func discRolls(_ slot: BuildGrade.Slot) -> String {
        let ceiling = slot.theoreticalMaxWeightedRolls
        return "\(rolls(min(slot.discEffectiveRolls, ceiling)))/\(rolls(ceiling))"
    }

    static func delta(_ value: Double) -> String {
        (value < 0 ? "−" : "+") + GradingFormat.oneDecimal(value.magnitude)
    }

    static func slots(_ slots: [DiscSlot: [StatKind]]) -> String {
        [DiscSlot.four, .five, .six].compactMap { slots[$0]?.first.map(mainName) }.joined(separator: " · ")
    }

    static func short(_ stat: StatKind) -> String {
        switch stat {
        case .critRate: "CR"
        case .critDMG: "CD"
        case .hp, .flatHP, .hpPercent: "HP"
        case .atk, .flatATK, .atkPercent: "ATK"
        case .def, .flatDEF, .defPercent: "DEF"
        case .impact, .impactPercent: "IMP"
        case .anomalyProficiency: "AP"
        case .anomalyMastery, .anomalyMasteryPercent: "AM"
        case .pen: "PEN"
        case .penRatio: "PR"
        case .energyRegen, .energyRegenPercent: "ER"
        case .sheerForce: "SF"
        case .physicalDMG, .fireDMG, .iceDMG, .electricDMG, .etherDMG, .windDMG: "DMG"
        }
    }

    static func whole(_ amount: StatAmount) -> String {
        let value = amount.value.formatted(Self.wholeNumberStyle)
        return value + (amount.stat.isPercent ? "%" : "")
    }
}
