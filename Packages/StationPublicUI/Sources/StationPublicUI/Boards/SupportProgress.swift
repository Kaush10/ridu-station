import StationCore

struct SupportProgress: Hashable, Sendable {
    static let defaults: Set<SkillKind> = [.core, .special]

    static func eligible(_ specialty: Specialty?) -> Bool {
        specialty == .support || specialty == .defense || specialty == .stun
    }

    let skills: Set<SkillKind>
    let remainingSkills: Set<SkillKind>
    let targets: [BuildGrade.KitTarget]
    let missingStats: Set<StatKind>
    let goalCount: Int

    init(build: AgentBuild, skills: Set<SkillKind>, profile: AgentBuildProfile?) {
        self.skills = skills
        let requirements = profile?.kitRequirements.filter { build.mindscape >= $0.minimumMindscape } ?? []
        goalCount = skills.count + requirements.count
        remainingSkills = skills.filter { kind in
            let maxLevel = kind == .core ? 7 : Self.moveCap(mindscape: build.mindscape)
            return (build.skills[kind] ?? 0) < maxLevel
        }
        targets = requirements.compactMap { requirement in
            requirement.evaluate(build).map { BuildGrade.KitTarget(requirement: requirement, evaluation: $0) }
        }
        missingStats = Set(requirements.map(\.stat)).subtracting(targets.map(\.stat))
    }

    static func moveCap(mindscape: Int) -> Int {
        mindscape >= 5 ? 16 : mindscape >= 3 ? 14 : 12
    }

    var skillsMet: Bool { !skills.isEmpty && remainingSkills.isEmpty }
    var met: Int { skills.count - remainingSkills.count + targets.filter(\.isMet).count }
    var complete: Bool { skillsMet && met == goalCount }
    var fraction: Double { Double(met) / Double(max(1, goalCount)) }
    var label: String { complete ? "Complete" : "In progress" }
}
