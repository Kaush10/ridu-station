import Foundation
import StationCore

public struct BuildHistoryBoard: Hashable, Sendable {
    public struct SlotStory: Hashable, Sendable {
        public let change: BuildDiff.SlotChange
        public let beforeSet: String?
        public let afterSet: String?
        /// The line a level-up added a roll to.
        public let newRollOn: StatKind?
        /// Another agent now wears the disc this slot lost.
        public let movedTo: (name: String, at: Date)?

        public static func == (a: SlotStory, b: SlotStory) -> Bool {
            a.change == b.change && a.movedTo?.name == b.movedTo?.name && a.movedTo?.at == b.movedTo?.at
        }

        public func hash(into hasher: inout Hasher) { hasher.combine(change) }
    }

    public let agent: AgentsBoard.Agent
    /// Newest first.
    public let snapshots: [BuildSnapshot]
    public let baseline: BuildSnapshot?
    public let isPinned: Bool
    public let compared: BuildSnapshot?
    public let statChanges: [BuildDiff.StatChange]
    public let slots: [SlotStory]

    public init?(_ inputs: PublicInputs, agent id: AgentID, comparedTo: Date? = nil,
                 profiles: AgentBuildProfiles? = nil) {
        let profiles = profiles ?? inputs.catalog.buildProfiles
        let roster = AgentsBoard(inputs, profiles: profiles)
        guard let agent = roster.agent(id), let uid = inputs.uid else { return nil }
        let history = inputs.archive.builds
        let snapshots = Array(history.snapshots(of: id, for: uid).reversed())
        let baselineRead = history.baseline(of: id, for: uid)
        let compared = comparedTo.flatMap { date in snapshots.first { $0.takenAt == date } } ?? snapshots.first
        self.agent = agent
        self.snapshots = snapshots
        baseline = baselineRead?.snapshot
        isPinned = { if case .pinned = baselineRead { true } else { false } }()
        self.compared = compared

        let profile = profiles.profile(for: id, specialty: agent.specialty, attribute: agent.attribute)
        let diff = baseline.flatMap { baseline in compared.flatMap { BuildDiff(baseline: baseline, current: $0) } }
        statChanges = profile.map { profile in (diff?.statChanges(profile: profile) ?? []).filter { $0.delta.magnitude >= 0.05 } } ?? []
        let sets = Dictionary(inputs.catalog.discSets.map { ($0.id, $0.name) }, uniquingKeysWith: { _, latest in latest })
        let others = roster.agents.filter { $0.id != id }
        slots = (diff?.slotChanges(profile: profile) ?? []).map { change in
            let lost = change.kind == .leveled ? nil : change.before
            let wearer = lost.flatMap { disc in
                others.first { $0.build?.value.disc(in: disc.slot).map { $0.isSameDisc(as: disc) } == true }
            }
            return SlotStory(change: change, beforeSet: change.before.flatMap { sets[$0.setID] },
                             afterSet: change.after.flatMap { sets[$0.setID] },
                             newRollOn: change.kind == .leveled ? Self.newRoll(change) : nil,
                             movedTo: wearer.flatMap { agent in agent.build.map { (agent.name, $0.readAt) } })
        }
    }

    public var isFirst: Bool { snapshots.count < 2 }

    public var unchanged: [DiscSlot] {
        let changed = Set(slots.map(\.change.slot))
        return DiscSlot.allCases.filter { !changed.contains($0) }
    }

    public var effectiveRolls: (before: Double, after: Double)? {
        guard let before = baseline?.numbers?.effectiveRolls, let after = compared?.numbers?.effectiveRolls else { return nil }
        return (before, after)
    }

    public var delta: Double? { effectiveRolls.map { $0.after - $0.before } }

    private static func newRoll(_ change: BuildDiff.SlotChange) -> StatKind? {
        guard let before = change.before, let after = change.after else { return nil }
        let old = Dictionary(before.subs.map { ($0.amount.stat, $0.amount.value) }, uniquingKeysWith: { _, latest in latest })
        return after.subs.first { ($0.amount.value - (old[$0.amount.stat] ?? 0)) > 0.05 }?.amount.stat
    }

    public static func == (a: BuildHistoryBoard, b: BuildHistoryBoard) -> Bool {
        a.agent == b.agent && a.snapshots == b.snapshots && a.baseline == b.baseline && a.compared == b.compared
            && a.slots == b.slots
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(agent)
        hasher.combine(snapshots)
    }
}

extension DriveDisc {
    /// The same disc read again, by either source: rolls are counted differently, so values are compared.
    func isSameDisc(as other: DriveDisc) -> Bool {
        slot == other.slot && setID == other.setID && level == other.level && main.stat == other.main.stat
            && Dictionary(subs.map { ($0.amount.stat, ($0.amount.value * 10).rounded()) },
                          uniquingKeysWith: { _, latest in latest })
            == Dictionary(other.subs.map { ($0.amount.stat, ($0.amount.value * 10).rounded()) },
                          uniquingKeysWith: { _, latest in latest })
    }
}
