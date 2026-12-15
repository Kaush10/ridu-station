import StationCore
import StationDesignKit
import SwiftUI

struct PullsBody: View {
    let board: PullsBoard
    let oddsUnavailable: Bool
    let present: (PullsSheet) -> Void
    let openHistory: () -> Void
    @Environment(PublicStation.self) private var station
    @State private var starting = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Group {
                if let plan = board.plans.active {
                    planMenu(plan)
                } else {
                    coldStart
                }
            }
            .animation(PublicMotion.reducedToFade(PublicMotion.passLatch, reduceMotion), value: board.plans.active?.id)

            PullsWalletCard(wallet: board.wallet, editWallet: { present(.wallet) }, forecast: { present(.forecast) })
            VStack(spacing: 4) {
                PullsSectionHeader("Pity") {
                    Button(action: openHistory) {
                        HStack(spacing: 5) {
                            Text(board.pitySource)
                            Image(systemName: "clock.arrow.circlepath")
                        }
                        .publicText(PullsStyle.sectionMeta)
                        .frame(minHeight: PublicMetric.tap)
                        .contentShape(.rect)
                    }
                    .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
                    .accessibilityHint("Opens History & Sync")
                }
                PullsDials(dials: board.dials,
                           step: { channel, step in Task { await station.stepPity(on: channel, by: step) } },
                           toggle: { channel in Task { await station.toggleGuarantee(on: channel) } })
            }
            if let plan = board.plans.active {
                if !plan.goals.isEmpty {
                    if let odds = board.odds {
                        PullsProbabilityChart(board: board)
                        PullsOutcomes(odds: odds)
                    } else if oddsUnavailable {
                        Text("Odds unavailable").publicText(PullsStyle.detail)
                    } else {
                        VStack(alignment: .leading, spacing: 14) {
                            PublicLoadingLine(width: 120, height: 40)
                            PublicLoadingLine(height: 162)
                            PublicLoadingLine(height: 14)
                        }
                        .frame(minHeight: 340)
                        .padding(16)
                        .publicSurface(.slab())
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Calculating plan odds")
                    }
                }
                if let note = board.pityNote { PullsPityNoteCard(note: note) }
                targets
            }
            PullsBangbooBay(bangboo: board.bangboo)
            PullsBanners(board: board)
            if let next = board.next {
                PullsSectionHeader(next.title, meta: next.detail).publicText(PullsStyle.sectionMeta)
                PullsNextPhase(next: next) { target in Task { await station.addTarget(target) } }
            }
        }
        .sensoryFeedback(trigger: board.plans.active?.id) { _, id in
            id == nil ? nil : PublicHaptics.passOpen
        }
        .task(id: board.plans.active?.avatar) {
            if case .riduStroll? = board.plans.active?.avatar {
                await station.loadRiduStroll()
            }
        }
    }

    private func planMenu(_ plan: SavedPullPlan) -> some View {
        let avatar = PullsBoard.Avatar(plan.avatar, catalog: station.inputs.catalog,
                                       stickers: station.inputs.companion.riduStroll,
                                       remoteArt: station.inputs.remoteArt)
        let summary = PullGoalSummary.compact(plan.goals) { station.inputs.catalog.agent($0)?.name ?? "Agent" }
        return HStack(spacing: 8) {
            Button { present(.planEditor(.edit(plan.id))) } label: {
                HStack(spacing: 12) {
                    PullsPlanAvatar(avatar: avatar, size: 54)
                        .publicPop(.medalPop, trigger: plan.avatar)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(plan.name).publicText(PublicTextStyle(23, .bold)).lineLimit(2)
                            Image(systemName: "pencil").fixedPublicFont(.symbol(14, .semibold))
                                .foregroundStyle(PublicColor.detail)
                        }
                        Text(summary.isEmpty ? "No targets" : summary).publicText(PullsStyle.detail).lineLimit(2)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
            .accessibilityLabel("Edit plan, \(plan.name)")
            .accessibilityValue(summary)
            .accessibilityAddTraits(.isHeader)
            .id(plan.id)
            .transition(reduceMotion ? .opacity : .scale(scale: 0.94, anchor: .leading).combined(with: .opacity))
            Menu {
                Section("Active Plans") {
                    ForEach(board.plans.available) { option in
                        Button {
                            guard option.id != plan.id else { return }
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
                Button("New Plan", systemImage: "plus") { present(.planEditor(.new)) }
                Button("Edit Plan", systemImage: "pencil") { present(.planEditor(.edit(plan.id))) }
                Button("Archive Plan", systemImage: "archivebox") {
                    Task { await station.archivePlan(plan.id) }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .fixedPublicFont(.symbol(24, .medium))
                    .foregroundStyle(PublicColor.detail)
                    .frame(width: PublicMetric.tap, height: PublicMetric.tap)
                    .contentShape(.rect)
            }
            .menuIndicator(.hidden)
            .accessibilityLabel("Manage plans")
        }
    }

    private var targets: some View {
        VStack(alignment: .leading, spacing: 12) {
            PullsSectionHeader("Targets") {
                if let horizon = board.odds?.horizon {
                    Text(horizon.title).publicText(PullsStyle.kicker)
                }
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
        VStack(spacing: 10) {
            Button("New Plan", systemImage: "plus") { present(.planEditor(.new)) }
                .buttonStyle(PullsStyle.sheetKey(.lit))
            HStack {
                Button("Pick an agent", systemImage: "person.crop.circle") { present(.planEditor(.catalog)) }
                Spacer()
                Menu("Start without an agent") {
                    ForEach(PullsPlanPreset.quick) { preset in
                        Button(preset.title) { start(preset) }
                    }
                    Button("Name unreleased agent", systemImage: "pencil") { present(.planEditor(.unreleased)) }
                }
            }
            .publicText(PullsStyle.detail)
            .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
            .frame(minHeight: PublicMetric.tap)
            if starting { PublicLoadingIndicator("Starting plan") }
            if let last = board.plans.archived.first {
                Button { present(.archivedPlans) } label: {
                    Label(last.name + " · archived", systemImage: "archivebox")
                        .publicText(PullsStyle.detail)
                        .frame(minHeight: PublicMetric.tap)
                }
                .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
            }
        }
        .disabled(starting)
        .alert("Couldn’t start plan", isPresented: $startFailed) { Button("OK", role: .cancel) {} }
        .sensoryFeedback(PublicHaptics.failure, trigger: startFailed) { _, failed in failed }
    }

    private func start(_ preset: PullsPlanPreset) {
        guard !starting else { return }
        starting = true
        Task {
            let saved = await station.startGenericPlan(preset)
            StationSound.play(saved ? .latch : .softError)
            startFailed = !saved
            starting = false
        }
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
