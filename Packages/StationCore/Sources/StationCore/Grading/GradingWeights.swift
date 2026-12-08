import Foundation

enum GradingWeights {
    // Weights compare one fixed S-rank roll. Percentage scaling uses level-60 agents with a
    // leveled W-Engine, where a flat ATK, HP, or DEF roll is roughly a third of the matching percent roll.
    static let critATK: [StatKind: Double] = [
        .critRate: 1, .critDMG: 1, .atkPercent: 0.75, .pen: 0.35, .flatATK: 0.25,
    ]
    static let critDEF: [StatKind: Double] = [
        .critRate: 0.85, .critDMG: 1, .defPercent: 0.85, .pen: 0.25, .flatDEF: 0.28,
    ]
    static let anomaly: [StatKind: Double] = [
        .anomalyProficiency: 1, .atkPercent: 0.8, .flatATK: 0.25, .pen: 0.3,
    ]
    static let rupture: [StatKind: Double] = [
        .critRate: 1, .critDMG: 1, .hpPercent: 0.85, .atkPercent: 0.35, .flatHP: 0.28, .flatATK: 0.12,
    ]
    static let stun: [StatKind: Double] = [
        .critRate: 0.8, .critDMG: 0.8, .atkPercent: 0.65, .pen: 0.3, .flatATK: 0.22, .anomalyProficiency: 0.25,
    ]
    static let atkScaling: [StatKind: Double] = [
        .atkPercent: 1, .flatATK: 0.33, .critRate: 0.25, .critDMG: 0.25, .pen: 0.1,
    ]
    static let proficiencySupport: [StatKind: Double] = [
        .anomalyProficiency: 1, .atkPercent: 0.6, .pen: 0.3, .flatATK: 0.2,
    ]
    static let atkShield: [StatKind: Double] = [
        .atkPercent: 1, .anomalyProficiency: 0.55, .flatATK: 0.33, .pen: 0.2,
    ]
    static let hpScaling: [StatKind: Double] = [
        .hpPercent: 1, .flatHP: 0.33, .critRate: 0.25, .critDMG: 0.25,
    ]
    static let defScaling: [StatKind: Double] = [
        .defPercent: 1, .flatDEF: 0.33, .critRate: 0.5, .critDMG: 0.5, .atkPercent: 0.35, .flatATK: 0.12,
    ]
}
