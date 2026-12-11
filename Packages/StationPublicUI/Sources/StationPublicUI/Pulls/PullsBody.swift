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
        let avatar = board.plans.active.map {
            PullsBoard.Avatar($0.avatar, catalog: station.inputs.catalog, stickers: station.inputs.companion.riduStroll,
                              remoteArt: station.inputs.remoteArt)
        }
        VStack(alignment: .leading, spacing: 30) {
            if let plan = board.plans.active, let avatar {
                if let odds = board.odds {
                    PullsScope(odds: odds, avatar: avatar, editAvatar: { present(.planEditor(.edit(plan.id))) },
                               setCashback: { enabled in Task { await station.setCashback(enabled) } })
                        .id(plan.id)
                } else {
                    Button { present(.planEditor(.edit(plan.id))) } label: {
                        PullsPlanAvatar(avatar: avatar, size: 78)
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                }
            } else {
                coldStart
            }
            VStack(alignment: .leading, spacing: 12) {
                PullsSectionHeader("Pity") {
                    Button(action: openHistory) {
                        HStack(spacing: 6) {
                            PullsDot(color: board.pitySource.hasPrefix("Synced") ? PullsStyle.green : PublicColor.unlit)
                            Text(board.pitySource)
                            Image(systemName: "chevron.right").fixedPublicFont(.symbol(11, .semibold))
                        }
                        .publicText(PullsStyle.sectionMeta)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens History & Sync")
                }
                PullsDials(dials: board.dials,
                           step: { channel, step in Task { await station.stepPity(on: channel, by: step) } },
                           toggle: { channel in Task { await station.toggleGuarantee(on: channel) } })
                if let note = board.pityNote { PullsPityNoteCard(note: note) }
            }
            VStack(alignment: .leading, spacing: 12) {
                PullsSectionHeader("Resources")
                PullsResourcesCard(wallet: board.wallet, farming: board.farming, now: board.odds?.now,
                                   horizon: board.odds?.horizon, planID: board.plans.active?.id,
                                   editWallet: { present(.wallet) }, forecast: { present(.forecast) })
            }
            if let plan = board.plans.active, let avatar { targets(plan, avatar: avatar) }
        }
        .task(id: board.plans.active?.avatar) {
            if case .riduStroll? = board.plans.active?.avatar {
                await station.loadRiduStroll()
            }
        }
    }

    private func targets(_ plan: SavedPullPlan, avatar: PullsBoard.Avatar) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            PullsSectionHeader("Targets") {
                if !board.targets.isEmpty {
                    Button("Edit") { present(.editTargets) }.publicText(PullsStyle.sectionMeta)
                }
            }
            if let alert = board.alert {
                PullsCallout(target: alert.target, title: alert.title, detail: alert.detail)
            }
            PullsTargetsCard(goals: board.odds?.goals ?? [], targets: board.targets, avatar: avatar,
                             markPulled: { present(.markPulled(nil)) },
                             archive: { Task { await station.archivePlan(plan.id) } },
                             addTarget: { present(.addTarget) })
        }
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

/// The plan picker beside the mode switch: the plan's name and a chevron, no housing, opening the native menu.
struct PullsPlanMenu: View {
    let plans: PullsBoard.Plans
    let present: (PullsSheet) -> Void
    @Environment(PublicStation.self) private var station

    var body: some View {
        if let plan = plans.active {
            Menu {
                Section("Active Plans") {
                    ForEach(plans.available) { option in
                        Button {
                            Task { await station.selectPlan(option.id) }
                        } label: {
                            if option.id == plan.id { Label(option.name, systemImage: "checkmark") }
                            else { Text(option.name) }
                        }
                    }
                }
                if !plans.archived.isEmpty {
                    Section("Archived") {
                        ForEach(plans.archived) { archived in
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
            } label: {
                HStack(spacing: 6) {
                    Text(plan.name).publicText(PullsStyle.menuLabel).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .fixedPublicFont(.symbol(12, .semibold))
                        .foregroundStyle(PullsStyle.menuChevron)
                        .accessibilityHidden(true)
                }
                .padding(.trailing, 2)
                .frame(minHeight: PublicMetric.tap)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .accessibilityLabel("Plan, \(plan.name)")
        }
    }
}

/// Every goal of the plan as a CRT portrait, its odds now and a meter ticked at 50, 75 and 95%, over one footer of
/// plan actions.
private struct PullsTargetsCard: View {
    let goals: [PullsBoard.Goal]
    let targets: [PullsBoard.Target]
    let avatar: PullsBoard.Avatar
    let markPulled: () -> Void
    let archive: () -> Void
    let addTarget: () -> Void
    @State private var confirmsArchive = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(goals.enumerated()), id: \.element.id) { index, goal in
                if index > 0 { PullsTargetsRule() }
                row(goal, number: index + 1)
                    .padding(.top, 12)
                    .padding(.bottom, 14)
            }
            if !goals.isEmpty { PullsTargetsRule() }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    keys
                    Spacer(minLength: 8)
                    addKey
                }
                VStack(alignment: .leading, spacing: 0) {
                    keys
                    addKey
                }
            }
            .padding(.leading, goals.isEmpty ? 0 : 24)
            .padding(.top, 6)
            .padding(.bottom, 4)
        }
        .padding(.vertical, 6)
        .padding(.leading, 14)
        .padding(.trailing, 16)
        .publicSurface(.slab())
        .confirmationDialog("\u{41}rchive plan?", isPresented: $confirmsArchive, titleVisibility: .visible) {
            Button("\u{41}rchive plan", role: .destructive, action: archive)
        } message: {
            Text("It moves to Archived Plans with its receipt.")
        }
    }

    private var keys: some View {
        HStack(spacing: 8) {
            if goals.first?.canMarkPulled == true {
                key("Mark pulled", symbol: "checkmark.circle", action: markPulled)
            }
            key("\u{41}rchive plan", symbol: "archivebox") { confirmsArchive = true }
        }
    }

    private var addKey: some View {
        Button("+ Target", action: addTarget)
            .publicText(PullsStyle.footerLink)
            .buttonStyle(.plain)
            .frame(minHeight: PublicMetric.tap)
            .fixedSize()
    }

    private func row(_ goal: PullsBoard.Goal, number: Int) -> some View {
        let target = targets.first { $0.target == goal.target }
        return HStack(alignment: .top, spacing: 12) {
            Text("\(number)").publicText(PullsStyle.number)
                .frame(width: 12, alignment: .leading)
                .padding(.top, 16)
            portrait(goal, target: target)
                .frame(width: 52, height: 52)
                .overlay(alignment: .bottom) { PullsStyle.color(goal.nowTone).frame(height: 3) }
                .clipShape(.rect(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 6) {
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
                layout {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(goal.rowName).publicText(PullsStyle.rowTitle).fixedSize(horizontal: false, vertical: true)
                            .accessibilityLabel(goal.name)
                        if let copy = goal.copy { PullsTabular(copy, size: 12, weight: .medium) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text(PullsFormat.odds(goal.nowProbability)).publicText(PullsStyle.targetFigure).fixedSize()
                }
                Text(goal.summary).publicText(PullsStyle.detail).fixedSize(horizontal: false, vertical: true)
                PullsScopeBar(fraction: goal.nowProbability, fill: .tone(goal.nowTone), height: 8, ticks: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func portrait(_ goal: PullsBoard.Goal, target: PullsBoard.Target?) -> some View {
        if goal.target == nil, goal.channel == .wEngine {
            Image(systemName: "opticaldisc").fixedPublicFont(.symbol(32, .regular))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(PublicColor.artGround)
                .overlay(alignment: .bottomTrailing) {
                    if let art = avatar.art {
                        PublicRemoteImage(art, focus: .top, fit: true)
                            .frame(width: 20, height: 20)
                            .background(PublicColor.artGround, in: .circle)
                            .clipShape(.circle)
                            .padding(3)
                    }
                }
                .accessibilityHidden(true)
        } else {
            AgentsPortrait(name: goal.name, art: target == nil ? avatar.art : target?.art,
                           attribute: target?.attribute, radius: 14, monogram: 18)
        }
    }

    private func key(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .publicText(PullsStyle.footerKey)
                .labelStyle(PullsKeyLabelStyle())
                .fixedSize()
                .padding(.leading, 8)
                .padding(.trailing, 12)
                .frame(height: 32)
                .publicSurface(.glass())
                .contentShape(.capsule)
        }
        .buttonStyle(PullsPressStyle())
        .frame(minHeight: PublicMetric.tap)
    }
}

private struct PullsKeyLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.fixedPublicFont(.symbol(15, .regular))
            configuration.title.lineLimit(1)
        }
    }
}

private struct PullsTargetsRule: View {
    var body: some View {
        PullsStyle.rule.frame(height: 1)
    }
}

/// The Top Drawer's Live Banners sheet: what runs now and the next phase's agents, addable as targets.
struct PullsBanners: View {
    let board: PullsBoard
    @Environment(PublicStation.self) private var station

    var body: some View {
        if let onNow = board.onNow {
            PullsSectionHeader("Live Banners", meta: onNow.detail).publicText(PullsStyle.sectionMeta)
            PullsOnNow(onNow: onNow)
        }
        if let next = board.next {
            PullsSectionHeader(next.title, meta: next.detail).publicText(PullsStyle.sectionMeta)
            PullsNextPhase(next: next) { target in Task { await station.addTarget(target) } }
        }
    }
}
