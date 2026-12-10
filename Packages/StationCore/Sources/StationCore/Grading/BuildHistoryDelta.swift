public struct BuildHistoryDelta: Hashable, Sendable {
    public let diff: BuildDiff
    public let statChanges: [BuildDiff.StatChange]
    public let slotChanges: [BuildDiff.SlotChange]

    public init?(baseline: BuildSnapshot?, active: AgentRoster.Read<AgentBuild>?, profile: AgentBuildProfile?) {
        guard let baseline, let active else { return nil }
        let grade = DiscGradingEngine.grade(active.value, profile: profile)
        let current = BuildSnapshot(build: active.value, grade: grade, takenAt: active.readAt)
        guard let diff = BuildDiff(baseline: baseline, current: current) else { return nil }
        self.diff = diff
        statChanges = profile.map { diff.statChanges(profile: $0) } ?? []
        slotChanges = diff.slotChanges(profile: profile)
    }
}
