import StationCore
import StationDesignKit
import SwiftUI

extension PublicStation {
    var libraryPlanner: PullPlanner { inputs.archive.plans.planner(of: inputs.uid) }

    func activateLibraryPlan(_ id: UUID) async -> Bool {
        let uid = inputs.uid
        let saved = await updatePlanner { planner, _ in planner.selectPlan(id) }
        return saved && inputs.uid == uid && libraryPlanner.activePlanID == id
    }

    func archiveLibraryPlan(_ id: UUID) async -> Bool {
        let uid = inputs.uid
        let catalog = inputs.catalog
        let saved = await updatePlanner { planner, now in planner.archivePlan(id: id, at: now, catalog: catalog) }
        return saved && inputs.uid == uid && libraryPlanner.archivedPlans.contains { $0.id == id }
    }

    func renameLibraryPlan(_ id: UUID, to name: String) async -> Bool {
        let uid = inputs.uid
        let saved = await updatePlanner { planner, now in planner.renamePlan(id, to: name, at: now) }
        return saved && inputs.uid == uid && libraryPlanner.activePlans.contains { $0.id == id && $0.name == name }
    }

    func restoreLibraryPlan(_ id: UUID) async -> Bool {
        let uid = inputs.uid
        let saved = await updatePlanner { planner, now in planner.restorePlan(id, at: now) }
        return saved && inputs.uid == uid && libraryPlanner.activePlans.contains { $0.id == id }
    }

    func copyLibraryPlan(_ plan: SavedPullPlan) async -> Bool {
        let uid = inputs.uid
        let existingIDs = Set(libraryPlanner.plans.map(\.id))
        let saved = await updatePlanner { planner, now in planner.duplicatePlan(plan.id, at: now) }
        return saved && inputs.uid == uid && libraryPlanner.activePlans.contains {
            !existingIDs.contains($0.id) && $0.name == "\(plan.name) Copy"
        }
    }
}

struct PullsSave: DynamicProperty {
    @State private(set) var running = false
    @State var failed = false

    func run(_ operation: @escaping @MainActor () async -> Bool, then: @escaping @MainActor () -> Void = {}) {
        guard !running else { return }
        running = true
        Task { @MainActor in
            let saved = await operation()
            running = false
            if saved {
                then()
            } else {
                failed = true
            }
        }
    }
}

extension View {
    func pullsSaveFeedback(_ save: PullsSave, message: String = "Check this plan and try again.") -> some View {
        disabled(save.running)
            .interactiveDismissDisabled(save.running)
            .alert("Couldn’t save changes", isPresented: save.$failed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(message)
            }
            .sensoryFeedback(PublicHaptics.failure, trigger: save.failed) { _, failed in failed }
    }
}

struct PullsLibraryPage<Content: View, Footer: View>: View {
    let content: Content
    let footer: Footer

    init(@ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.content = content()
        self.footer = footer()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, PublicMetric.gutter)
            .padding(.vertical, 12)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
    }
}

extension PullsLibraryPage where Footer == EmptyView {
    init(@ViewBuilder content: () -> Content) {
        self.init(content: content, footer: { EmptyView() })
    }
}

struct PullsLibraryKey: View {
    let title: String
    var running = false
    let action: () -> Void

    var body: some View {
        Button(running ? "Saving…" : title, action: action)
            .buttonStyle(PullsStyle.sheetKey(.lit, working: running))
            .padding(.horizontal, PublicMetric.gutter)
            .padding(.vertical, 8)
    }
}

struct PullsLibraryIdentity: View {
    let plan: SavedPullPlan
    let detail: String
    var size: CGFloat = 52

    var body: some View {
        HStack(spacing: 12) {
            PullsLibraryAvatar(plan: plan, size: size)
            VStack(alignment: .leading, spacing: 3) {
                Text(plan.name).publicText(PullsStyle.rowTitle)
                if !detail.isEmpty {
                    Text(detail).publicText(PullsStyle.detail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

struct PullsLibraryAvatar: View {
    let plan: SavedPullPlan
    let size: CGFloat
    @Environment(PublicStation.self) private var station

    var body: some View {
        let inputs = station.inputs
        let kind = plan.avatar == .none
            ? (plan.completedGoals.last?.namedTarget ?? plan.namedTargets.first).map { PlanAvatar.agent($0.agent) } ?? .none
            : plan.avatar
        PullsPlanAvatar(avatar: PullsBoard.Avatar(kind, catalog: inputs.catalog,
                                               stickers: inputs.companion.riduStroll, remoteArt: inputs.remoteArt),
                        size: size)
            .accessibilityHidden(true)
    }
}

struct PullsLibraryLine<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 10) {
            Text(title).publicText(PullsStyle.cardTitle)
            Spacer(minLength: 4)
            trailing
        }
        .frame(minHeight: PublicMetric.tap)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct PullsLibraryChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .fixedPublicFont(.symbol(12, .semibold))
            .foregroundStyle(PublicColor.detail)
            .accessibilityHidden(true)
    }
}

func pullsLibraryGoalSummary(_ plan: SavedPullPlan, catalog: PublicCatalog) -> String {
    PullGoalSummary.compact(plan.goals) { catalog.agent($0)?.name ?? "Agent \($0.rawValue)" }
}

extension View {
    func pullsPage(_ title: String) -> some View {
        background {
            PublicSurface(shape: .rounded(0), paints: [PublicSurface.sheetGround])
                .ignoresSafeArea()
        }
        .navigationTitle(title)
        .toolbarTitleDisplayMode(.inline)
        #if os(iOS)
        .toolbarBackground(.hidden, for: .navigationBar)
        #endif
    }
}
