import StationCore
import StationDesignKit
import SwiftUI

struct PullsBody: View {
    let board: PullsBoard
    let oddsUnavailable: Bool
    let present: (PullsSheet) -> Void
    let openHistory: () -> Void
    @Environment(PublicStation.self) private var station
    @State private var starting: String?
    @State private var planPicks = 0

    var body: some View {
        VStack(alignment: .leading, spacing: PublicMetric.sectionGap) {
            if let plan = board.plans.active {
                planMenu(plan)
                let avatar = PullsBoard.Avatar(plan.avatar, catalog: station.inputs.catalog,
                                               stickers: station.inputs.companion.riduStroll,
                                               remoteArt: station.inputs.remoteArt)
                if let odds = board.odds {
                    PullsScope(odds: odds, avatar: avatar, editAvatar: { present(.planEditor(.edit(plan.id))) },
                               setCashback: { enabled in Task { await station.setCashback(enabled) } })
                        .id(plan.id)
                } else {
                    HStack(spacing: 12) {
                        if !board.simulation.planner.activeGoals.isEmpty {
                            if oddsUnavailable {
                                Text("Odds unavailable").publicText(PullsStyle.detail)
                            } else {
                                VStack(alignment: .leading, spacing: 12) {
                                    PublicLoadingLine(width: 120, height: 40)
                                    PublicLoadingLine(height: 14)
                                }
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("Calculating plan odds")
                            }
                        }
                        Spacer(minLength: 0)
                        Button { present(.planEditor(.edit(plan.id))) } label: {
                            PullsPlanAvatar(avatar: avatar, size: 76)
                        }
                        .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
                        .accessibilityLabel("Edit plan avatar, \(avatar.title)")
                    }
                    .padding(16)
                    .publicSurface(.slab())
                }
                targets
            } else {
                coldStart
            }
            PullsBanners(board: board)
            if let next = board.next {
                PullsSectionHeader(next.title, meta: next.detail).publicText(PullsStyle.sectionMeta)
                PullsNextPhase(next: next) { target in Task { await station.addTarget(target) } }
            }
            PullsSectionHeader("Pity") {
                Button(board.pitySource, action: openHistory)
                    .publicText(PullsStyle.sectionMeta)
                    .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
                    .accessibilityHint("Opens History & Sync")
            }
            PullsDials(dials: board.dials,
                       step: { channel, step in Task { await station.stepPity(on: channel, by: step) } },
                       toggle: { channel in Task { await station.toggleGuarantee(on: channel) } })
            if let note = board.pityNote { PullsPityNoteCard(note: note) }
            PullsBangbooBay(bangboo: board.bangboo)
            PullsSectionHeader("Resources", meta: board.wallet.setLabel).publicText(PullsStyle.sectionMeta)
            PullsWalletCard(wallet: board.wallet, editWallet: { present(.wallet) }, forecast: { present(.forecast) })
        }
        .task(id: board.plans.active?.avatar) {
            if case .riduStroll? = board.plans.active?.avatar {
                await station.loadRiduStroll()
            }
        }
    }

    private func planMenu(_ plan: SavedPullPlan) -> some View {
        HStack(spacing: 12) {
            Text(plan.name).publicText(PublicTextStyle(28, .bold))
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            Menu {
                Section("Active Plans") {
                    ForEach(board.plans.available) { option in
                        Button {
                            guard option.id != plan.id else { return }
                            planPicks += 1
                            Task { await station.selectPlan(option.id) }
                        } label: {
                            if option.id == plan.id { Label(option.name, systemImage: "checkmark") }
                            else { Text(option.name) }
                        }
                    }
                }
                if !board.plans.archived.isEmpty {
                    Section("Archived") {
                        ForEach(board.plans.archived) { archived in
                            Button {
                                present(.archivedPlan(archived.id))
                            } label: {
                                let spent = archived.archiveReceipt.map { " · \($0.pullsSpent) pulls" } ?? ""
                                Text(archived.name + spent)
                            }
                        }
                    }
                }
                Button("Start Next Plan", systemImage: "plus") { present(.planEditor(.new)) }
                Button("Archive Plan", systemImage: "archivebox") {
                    planPicks += 1
                    Task { await station.archivePlan(plan.id) }
                }
            } label: {
                HStack(spacing: 5) {
                    Text("Plan")
                    Image(systemName: "chevron.up.chevron.down").accessibilityHidden(true)
                }
                .publicText(PullsStyle.keyLabel)
                .frame(minHeight: PublicMetric.tap)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .sensoryFeedback(PublicHaptics.selection, trigger: planPicks)
        }
    }

    private var targets: some View {
        VStack(alignment: .leading, spacing: 12) {
            PullsSectionHeader("Targets") {
                if !board.simulation.planner.queue.isEmpty {
                    Button("Edit") { present(.editTargets) }
                        .publicText(PullsStyle.sectionMeta)
                        .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
                }
            }
            if let alert = board.alert {
                PullsCallout(target: alert.target, title: alert.title, detail: alert.detail)
            }
            if let odds = board.odds {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(odds.goals) { goal in
                        PullsGoalRow(goal: goal) { present(.markGoal(goal.id)) }
                        PullsHairline()
                    }
                    addTarget
                }
                .padding(14)
                .publicSurface(.slab())
            } else {
                if let plan = board.plans.active, !plan.goals.isEmpty {
                    let context = PullsContext(station.inputs, engine: GachaProbabilityEngine())
                    ForEach(plan.goals) { goal in
                        HStack {
                            Text(goal.namedTarget.map(context.name(of:)) ?? goal.displayTitle)
                                .publicText(PullsStyle.rowTitle)
                            Spacer()
                            if !oddsUnavailable {
                                PublicLoadingLine(width: 50, height: 14)
                            }
                        }
                    }
                }
                addTarget
            }
        }
    }

    private var addTarget: some View {
        Button("Add an agent or W-Engine", systemImage: "plus") { present(.addTarget) }
            .publicText(PullsStyle.detail)
            .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
            .frame(minHeight: 44)
    }

    private var coldStart: some View {
        VStack(spacing: 13) {
            Button { present(.planEditor(.new)) } label: {
                PullsPlanAvatar(avatar: .init(.none, catalog: station.inputs.catalog, stickers: nil, remoteArt: false),
                                size: 102)
            }
            .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
            .accessibilityLabel("Start a plan")
            Text(board.plans.archived.isEmpty ? "Start a Plan" : "Start Next Plan")
                .publicText(PublicTextStyle(30, .bold))
                .accessibilityAddTraits(.isHeader)
            if let last = board.plans.archived.first {
                Button { present(.archivedPlans) } label: {
                    Label(last.name + " · archived", systemImage: "archivebox")
                        .publicText(PullsStyle.detail)
                }
                .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
                if let receipt = last.archiveReceipt {
                    Text(receipt.completedGoalsSummary).publicText(PullsStyle.muted)
                }
            }
            Button("Pick an Agent", systemImage: "person.crop.circle") { present(.planEditor(.catalog)) }
                .buttonStyle(PullsStyle.sheetKey(.lit))
            Button("Name Unreleased Agent", systemImage: "pencil") { present(.planEditor(.unreleased)) }
                .buttonStyle(PullsStyle.sheetKey(.metal))
            Text("Quick Generic Odds").publicText(PullsStyle.kicker)
            HStack(spacing: 8) {
                ForEach(PullsPlanPreset.quick) { preset in
                    Button {
                        let goals = PullsPlanPreset.goals(agent: nil, label: nil, mindscape: preset.mindscape,
                                                         engine: preset.engine)
                        guard starting == nil else { return }
                        starting = preset.id
                        Task {
                            await station.savePlan(id: nil, name: preset.title, goals: goals, avatar: .none)
                            starting = nil
                        }
                    } label: {
                        if starting == preset.id {
                            PublicLoadingIndicator("Starting \(preset.title)").frame(maxWidth: .infinity)
                        } else {
                            Text(preset.title).frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .sensoryFeedback(PublicHaptics.metalKey, trigger: starting) { _, now in now != nil }
        .disabled(starting != nil)
        .frame(maxWidth: .infinity)
        .padding(16)
        .publicSurface(.slab())
    }
}

struct PullsBanners: View {
    let board: PullsBoard

    var body: some View {
        if let onNow = board.onNow {
            PullsSectionHeader("Live Banners", meta: onNow.detail).publicText(PullsStyle.sectionMeta)
            PullsOnNow(onNow: onNow)
        }
    }
}

private struct PullsGoalRow: View {
    let goal: PullsBoard.Goal
    let markPulled: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(goal.name).publicText(PullsStyle.rowTitle)
                Spacer(minLength: 8)
                Text(PullsFormat.odds(goal.probability)).publicText(PullsStyle.body)
            }
            Canvas { context, size in
                let rail = CGRect(x: 0, y: 4, width: size.width, height: 5)
                let color = switch goal.lip {
                case .crimson: PullsStyle.red
                case .amber: PullsStyle.amber
                default: PullsStyle.green
                }
                context.fill(Path(roundedRect: rail, cornerRadius: 2), with: .color(PullsStyle.well))
                context.fill(Path(roundedRect: CGRect(x: 0, y: 4, width: size.width * goal.probability, height: 5),
                                  cornerRadius: 2), with: .color(color))
                for milestone in [0.50, 0.75, 0.95] {
                    let tick = CGRect(x: size.width * milestone, y: 1, width: 1, height: 11)
                    context.fill(Path(tick), with: .color(PublicColor.detail))
                }
            }
            .frame(height: 13)
            .accessibilityHidden(true)
            Text(goal.detail).publicText(PullsStyle.muted)
            if goal.canMarkPulled { PullsMarkPulledKey(action: markPulled) }
        }
    }
}
