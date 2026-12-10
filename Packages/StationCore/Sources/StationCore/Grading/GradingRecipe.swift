import Foundation

struct GradingRecipe: Sendable {
    typealias Mains = (optimal: Set<StatKind>, allowed: Set<StatKind>)

    var role: RoleClass
    var weights: [StatKind: Double]
    var four: Mains
    var five: Mains
    var six: Mains
    var coreStats: [StatKind]
    var fourPiece: Set<Int> = []
    var kitRequirements: [KitRequirement] = []
    /// The stat-screen CRIT Rate past which rolls are wasted. Nil when the kit converts the excess.
    var critRateCap: Double? = 100

    static let elementalDMG: Set<StatKind> = [.physicalDMG, .fireDMG, .iceDMG, .electricDMG, .etherDMG, .windDMG]

    static func elements(for attribute: Attribute?) -> Set<StatKind> {
        switch attribute {
        case nil: elementalDMG
        case .physical?: [.physicalDMG]
        case .fire?: [.fireDMG]
        case .ice?: [.iceDMG]
        case .electric?: [.electricDMG]
        case .ether?: [.etherDMG]
        case .wind?: [.windDMG]
        default: []
        }
    }

    static func critDPS(_ elements: Set<StatKind>) -> GradingRecipe {
        GradingRecipe(role: .critDPS, weights: GradingWeights.critATK,
                      four: ([.critRate, .critDMG], [.atkPercent]),
                      five: (elements.isEmpty ? [.atkPercent, .penRatio] : elements.union([.penRatio]), [.atkPercent]),
                      six: ([.atkPercent], []),
                      coreStats: [.critRate, .critDMG, .atk])
    }

    static func armorer(_ elements: Set<StatKind>) -> GradingRecipe {
        GradingRecipe(role: .critDPS, weights: GradingWeights.critDEF,
                      four: ([.critRate, .critDMG], [.defPercent]),
                      five: (elements.union([.defPercent]), [.penRatio]),
                      six: ([.defPercent], []),
                      coreStats: [.def, .critRate, .critDMG], critRateCap: nil)
    }

    static func anomaly(_ elements: Set<StatKind>) -> GradingRecipe {
        GradingRecipe(role: .anomaly, weights: GradingWeights.anomaly,
                      four: ([.anomalyProficiency], [.atkPercent]),
                      five: (elements.isEmpty ? [.atkPercent, .penRatio] : elements.union([.penRatio]), [.atkPercent]),
                      six: ([.anomalyMasteryPercent], [.atkPercent]),
                      coreStats: [.anomalyProficiency, .atk])
    }

    static func rupture(_ elements: Set<StatKind>) -> GradingRecipe {
        GradingRecipe(role: .rupture, weights: GradingWeights.rupture,
                      four: ([.critRate, .critDMG], [.hpPercent]),
                      five: elements.isEmpty ? ([.hpPercent], []) : (elements, [.hpPercent]),
                      six: ([.hpPercent], []),
                      coreStats: [.hp, .critRate, .critDMG])
    }

    static func stun(_ elements: Set<StatKind>, weights: [StatKind: Double] = GradingWeights.stun) -> GradingRecipe {
        GradingRecipe(role: .stun, weights: weights,
                      four: ([.critRate], [.critDMG, .atkPercent]),
                      five: (elements.union([.atkPercent]), [.penRatio]),
                      six: ([.impactPercent], [.atkPercent, .energyRegenPercent]),
                      coreStats: [.impact, .energyRegen])
    }

    static func support(_ weights: [StatKind: Double], scaling: StatKind) -> GradingRecipe {
        GradingRecipe(role: .supportBreakpoint, weights: weights,
                      four: ([scaling], [.critRate]),
                      five: ([scaling], [.penRatio]),
                      six: ([.energyRegenPercent], [scaling]),
                      coreStats: [scalingTotal(scaling), .energyRegen])
    }

    static func defense(_ weights: [StatKind: Double], scaling: StatKind, _ elements: Set<StatKind>) -> GradingRecipe {
        GradingRecipe(role: .defense, weights: weights,
                      four: ([scaling], [.critRate, .critDMG]),
                      five: ([scaling], elements),
                      six: ([scaling], [.energyRegenPercent, .impactPercent]),
                      coreStats: [scalingTotal(scaling)])
    }

    func optimal(_ slot: DiscSlot, _ stats: StatKind...) -> GradingRecipe {
        editing(slot) { $0 = ($0.optimal.union(stats), $0.allowed.subtracting(stats)) }
    }

    func allowing(_ slot: DiscSlot, _ stats: StatKind...) -> GradingRecipe {
        editing(slot) { $0 = ($0.optimal, $0.allowed.union(stats)) }
    }

    func mains(_ slot: DiscSlot, optimal: Set<StatKind>, allowed: Set<StatKind>) -> GradingRecipe {
        editing(slot) { $0 = (optimal, allowed) }
    }

    func weighting(_ weights: [StatKind: Double]) -> GradingRecipe {
        var copy = self
        copy.weights.merge(weights) { _, new in new }
        return copy
    }

    func fourPiece(_ ids: Int...) -> GradingRecipe {
        var copy = self
        copy.fourPiece.formUnion(ids)
        return copy
    }

    func cappingCritRate(at limit: Double) -> GradingRecipe {
        var copy = self
        copy.critRateCap = limit
        return copy
    }

    func highlighting(_ stats: StatKind...) -> GradingRecipe {
        var copy = self
        copy.coreStats = stats
        return copy
    }

    func requires(_ stat: StatKind, _ target: Double, _ label: String, minimumMindscape: Int = 0,
                  aboveTargetCredit: Double? = nil) -> GradingRecipe {
        var copy = self
        guard let requirement = KitRequirement(stat, target: target, label: label, minimumMindscape: minimumMindscape,
                                               aboveTargetCredit: aboveTargetCredit)
        else { preconditionFailure("Invalid bundled kit requirement for \(stat)") }
        copy.kitRequirements.append(requirement)
        return copy
    }

    var profile: AgentBuildProfile? {
        guard let four = AgentBuildProfile.MainStatRule(optimal: four.optimal, allowed: four.allowed),
              let five = AgentBuildProfile.MainStatRule(optimal: five.optimal, allowed: five.allowed),
              let six = AgentBuildProfile.MainStatRule(optimal: six.optimal, allowed: six.allowed)
        else { return nil }
        let mains = [four, five, six].reduce(into: Set<StatKind>()) { $0.formUnion($1.optimal.union($1.allowed)) }
        let valued = Set(weights.filter { $0.value >= 0.75 }.keys).union(mains)
        let critCap = (weights[.critRate] ?? 0) > 0 ? critRateCap.flatMap { AgentBuildProfile.Overcap(.critRate, limit: $0) } : nil
        return AgentBuildProfile(
            roleClass: role, substatWeights: weights, slotFour: four, slotFive: five, slotSix: six,
            preferredFourPiece: fourPiece,
            preferredTwoPiece: Set(EnkaTables.bundled.twoPieceStats.filter { valued.contains($0.value) }.keys),
            coreStats: coreStats, kitRequirements: kitRequirements,
            overcaps: critCap.map { [$0] } ?? [])
    }

    private static func scalingTotal(_ stat: StatKind) -> StatKind {
        switch stat {
        case .atkPercent: .atk
        case .hpPercent: .hp
        case .defPercent: .def
        default: preconditionFailure("Unsupported grading scaling stat \(stat)")
        }
    }

    private func editing(_ slot: DiscSlot, _ change: (inout Mains) -> Void) -> GradingRecipe {
        var copy = self
        switch slot {
        case .four: change(&copy.four)
        case .five: change(&copy.five)
        case .six: change(&copy.six)
        case .one, .two, .three: break
        }
        return copy
    }
}
