import StationCore
import StationDesignKit
import SwiftUI

struct PullsLibrarySheet: View {
    private enum Page: Hashable {
        case actions(UUID), confirmArchive(UUID), archive, receipt(SavedPullPlan)
    }

    private struct Editor: Identifiable {
        let entry: PullsPlanEntry
        var plan: SavedPullPlan? = nil
        var id: PullsPlanEntry { entry }
    }

    private let rootActions: UUID?
    @State private var path: [Page] = []
    @State private var editor: Editor?
    @State private var renaming = false
    @State private var renamingID: UUID?
    @State private var draftName = ""
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss
    private var save = PullsSave()

    init(board: PullsBoard, actions: Bool) {
        rootActions = actions ? board.plans.active?.id : nil
    }

    private var planner: PullPlanner { station.libraryPlanner }

    var body: some View {
        StationNavigationDrawer(path: $path, prefersFull: path.contains(.archive), dismissDisabled: save.running,
                                heroHeight: rootActions == nil ? 550 : 490) {
            Group {
                if let rootActions {
                    actions(rootActions)
                } else {
                    library
                }
            }
            .navigationDestination(for: Page.self, destination: destination)
        }
        .sheet(item: $editor) { editor in
            PullsPlanEditor(entry: editor.entry, plan: editor.plan)
        }
        .alert("Rename plan", isPresented: $renaming) {
            TextField("Plan name", text: $draftName)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                guard let id = renamingID, let name = draftName.trimmedOrNil else { return }
                save.run { await station.renameLibraryPlan(id, to: name) }
            }
            .disabled(draftName.trimmedOrNil == nil)
        }
        .onChange(of: planner.activePlanID) { previous, _ in
            guard let previous,
                  planner.archivedPlans.contains(where: { $0.id == previous && $0.isCompleted }) else { return }
            dismiss()
        }
        .pullsSaveFeedback(save)
    }

    private var library: some View {
        PullsLibraryPage {
            if planner.activePlans.isEmpty {
                Text("No active plans").publicText(PullsStyle.detail)
            }
            VStack(spacing: 0) {
                ForEach(planner.activePlans) { plan in
                    HStack(spacing: 4) {
                        Button {
                            save.run { await station.activateLibraryPlan(plan.id) } then: { dismiss() }
                        } label: {
                            HStack(spacing: 8) {
                                PullsLibraryIdentity(plan: plan, detail: libraryDetail(for: plan))
                                if plan.id == planner.activePlanID {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(PullsStyle.green)
                                        .accessibilityHidden(true)
                                }
                            }
                            .padding(.vertical, 9)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
                        .accessibilityAddTraits(plan.id == planner.activePlanID ? .isSelected : [])
                        Button {
                            path.append(.actions(plan.id))
                        } label: {
                            Image(systemName: "ellipsis")
                                .foregroundStyle(PublicColor.detail)
                                .frame(width: PublicMetric.tap, height: PublicMetric.tap)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
                        .accessibilityLabel("Actions for \(plan.name)")
                    }
                    PullsHairline()
                }
                NavigationLink(value: Page.archive) {
                    PullsLibraryLine(title: "Archived plans") {
                        Text("\(planner.archivedPlans.count) plans").publicText(PullsStyle.detail)
                        PullsLibraryChevron()
                    }
                    .padding(.vertical, 6)
                }
                .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
                PullsHairline()
            }
            Text("Wallet and pity are shared across plans.").publicText(PullsStyle.detail)
        } footer: {
            PullsLibraryKey(title: "New plan") { editor = Editor(entry: .new) }
        }
        .pullsPage("Plans")
    }

    private func libraryDetail(for plan: SavedPullPlan) -> String {
        let count = plan.goals.count
        if plan.id == planner.activePlanID {
            let goals = "\(count) \(count == 1 ? "goal" : "goals")"
            return planner.wallet.map { "\(goals) · \($0.limitedPulls) pulls available" } ?? goals
        }
        return pullsLibraryGoalSummary(plan, catalog: station.inputs.catalog)
    }

    @ViewBuilder
    private func destination(_ page: Page) -> some View {
        switch page {
        case .actions(let id):
            actions(id)
        case .confirmArchive(let id):
            confirmArchive(id)
        case .archive:
            PullsArchivePage(plans: planner.archivedPlans, close: { dismiss() }) { plan in
                path.append(.receipt(plan))
            }
        case .receipt(let plan):
            PullsReceiptPage(plan: plan, close: { dismiss() })
        }
    }

    private func actions(_ id: UUID) -> some View {
        let plan = planner.activePlans.first { $0.id == id }
        return PullsLibraryPage {
            if let plan {
                PullsLibraryIdentity(plan: plan, detail: pullsLibraryGoalSummary(plan, catalog: station.inputs.catalog))
                VStack(spacing: 0) {
                    PullsHairline()
                    action("Rename") {
                        renamingID = plan.id
                        draftName = plan.name
                        renaming = true
                    }
                    action("Edit goals") {
                        editor = Editor(entry: .edit(plan.id), plan: plan)
                    }
                    action("Duplicate") {
                        save.run { await station.copyLibraryPlan(plan) } then: { dismiss() }
                    }
                    PullsHairline()
                    action("Archive Plan") { path.append(.confirmArchive(plan.id)) }
                }
            } else {
                Text("This plan is unavailable.").publicText(PullsStyle.detail)
            }
        }
        .pullsPage(plan?.name ?? "Plan actions")
    }

    private func action(_ title: String, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            PullsLibraryLine(title: title) { PullsLibraryChevron() }
                .padding(.vertical, 5)
        }
        .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
    }

    private func confirmArchive(_ id: UUID) -> some View {
        let plan = planner.activePlans.first { $0.id == id }
        let next = planner.activePlanID == id ? planner.activePlans.first { $0.id != id } : planner.activePlan
        return PullsLibraryPage {
            if let plan {
                VStack(spacing: 10) {
                    Text("Move \(plan.name) to archived plans?").publicText(PublicTextStyle(23, .bold))
                        .accessibilityAddTraits(.isHeader)
                    Text(archiveSummary(plan.goals.count)).publicText(PullsStyle.detail)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                Group {
                    if let next {
                        PullsLibraryIdentity(plan: next, detail: "Next active plan", size: 44)
                    } else {
                        Text("No other plan will be active.").publicText(PullsStyle.detail)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                }
                .padding(10)
                .publicSurface(.well(radius: 14))
            } else {
                Text("This plan is unavailable.").publicText(PullsStyle.detail)
            }
        } footer: {
            if let plan {
                PullsLibraryKey(title: "Archive Plan", running: save.running) {
                    save.run { await station.archiveLibraryPlan(plan.id) } then: { dismiss() }
                }
            }
        }
        .pullsPage("Archive Plan")
    }

    private func archiveSummary(_ count: Int) -> String {
        let detail: String
        switch count {
        case 0: detail = "The plan will move to archived plans."
        case 1: detail = "Its unfinished goal will move to archived plans."
        default: detail = "Its \(count) unfinished goals will move to archived plans."
        }
        return detail + "\nYour wallet and pity are shared across plans."
    }
}
