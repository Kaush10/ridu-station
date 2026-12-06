import StationCore
import StationDesignKit
import SwiftUI

struct PullsBody: View {
    let board: PullsBoard
    let present: (PullsSheet) -> Void
    let openHistory: () -> Void
    @Environment(PublicStation.self) private var station
    @State private var starting = false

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
                    Button { present(.planEditor(.edit(plan.id))) } label: {
                        PullsPlanAvatar(avatar: avatar, size: 78)
                    }
                    .buttonStyle(.plain)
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
                Button("Archive Plan", systemImage: "archivebox") { Task { await station.archivePlan(plan.id) } }
            } label: {
                HStack(spacing: 5) {
                    Text("Plan")
                    Image(systemName: "chevron.down").accessibilityHidden(true)
                }
                .publicText(PullsStyle.keyLabel)
                .padding(.horizontal, 13)
                .padding(.vertical, 9)
            }
            .buttonStyle(.plain)
            #if os(iOS)
            .glassEffect(.regular.interactive(), in: .capsule)
            #endif
        }
    }

    private var targets: some View {
        VStack(alignment: .leading, spacing: 12) {
            PullsSectionHeader("Targets") {
                if !board.targets.isEmpty {
                    Button("Edit") { present(.editTargets) }.publicText(PullsStyle.sectionMeta)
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
                addTarget
            }
        }
    }

    private var addTarget: some View {
        Button("Add an agent or W-Engine", systemImage: "plus") { present(.addTarget) }
            .publicText(PullsStyle.detail)
            .frame(minHeight: 44)
    }

    private var coldStart: some View {
        VStack(spacing: 13) {
            Button { present(.planEditor(.new)) } label: {
                PullsPlanAvatar(avatar: .init(.none, catalog: station.inputs.catalog, stickers: nil, remoteArt: false),
                                size: 102)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Start a plan")
            Text(board.plans.archived.isEmpty ? "Start a Plan" : "Start Next Plan")
                .publicText(PublicTextStyle(30, .bold))
                .accessibilityAddTraits(.isHeader)
            if let last = board.plans.archived.first {
                Button { present(.archivedPlans) } label: {
                    Label(last.name + " · archived", systemImage: "archivebox")
                        .publicText(PullsStyle.detail)
                }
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
                        starting = true
                        Task {
                            await station.savePlan(id: nil, name: preset.title, goals: goals, avatar: .none)
                            starting = false
                        }
                    } label: {
                        Text(preset.title).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .disabled(starting)
        }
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
