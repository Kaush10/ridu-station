import Foundation

enum GradingWeights {
    static let critATK: [StatKind: Double] = [
        .critRate: 1, .critDMG: 1, .atkPercent: 0.75, .pen: 0.35, .flatATK: 0.25,
    ]
    static let critDEF: [StatKind: Double] = [
        .critRate: 1, .critDMG: 1, .defPercent: 0.75, .pen: 0.35, .flatDEF: 0.25,
    ]
    static let anomaly: [StatKind: Double] = [
        .anomalyProficiency: 1, .atkPercent: 0.75, .flatATK: 0.3, .pen: 0.3, .critRate: 0, .critDMG: 0,
    ]
    static let rupture: [StatKind: Double] = [
        .critRate: 1, .critDMG: 1, .hpPercent: 0.75, .atkPercent: 0.5, .flatHP: 0.25, .flatATK: 0.2, .pen: 0,
    ]
    static let stun: [StatKind: Double] = [
        .critRate: 1, .critDMG: 0.75, .atkPercent: 0.75, .pen: 0.35, .flatATK: 0.25,
    ]
    static let atkScaling: [StatKind: Double] = [
        .atkPercent: 1, .flatATK: 0.5, .critRate: 0.25, .critDMG: 0.25, .pen: 0.1,
    ]
    static let proficiencySupport: [StatKind: Double] = [
        .anomalyProficiency: 1, .atkPercent: 0.75, .pen: 0.5, .flatATK: 0.25, .critRate: 0.2,
    ]
    static let atkShield: [StatKind: Double] = [
        .atkPercent: 1, .anomalyProficiency: 0.75, .flatATK: 0.5, .pen: 0.2,
    ]
    static let hpScaling: [StatKind: Double] = [
        .hpPercent: 1, .flatHP: 0.5, .critRate: 0.25, .critDMG: 0.25,
    ]
    static let defScaling: [StatKind: Double] = [
        .defPercent: 1, .flatDEF: 0.5, .critRate: 0.35, .critDMG: 0.35,
    ]
}
