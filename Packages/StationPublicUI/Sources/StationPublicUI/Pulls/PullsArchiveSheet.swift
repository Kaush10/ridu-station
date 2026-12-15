import StationCore
import StationDesignKit
import SwiftUI

struct PullsArchiveSheet: View {
    let plans: [SavedPullPlan]
    var receiptID: UUID? = nil
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss
    @State private var receipt: SavedPullPlan?

    var body: some View {
        let ids = Set(plans.map(\.id))
        let current = station.libraryPlanner.archivedPlans.filter { ids.contains($0.id) }
        StationNavigationDrawer(prefersFull: receiptID != nil || receipt != nil, heroHeight: 560) {
            Group {
                if let receiptID {
                    if let plan = current.first(where: { $0.id == receiptID }) {
                        PullsReceiptPage(plan: plan) { dismiss() }
                    } else {
                        PullsLibraryPage {
                            Text("This receipt is unavailable.").publicText(PullsStyle.detail)
                        }
                        .pullsPage("Receipt")
                    }
                } else {
                    PullsArchivePage(plans: current, close: { dismiss() }) { receipt = $0 }
                }
            }
            .navigationDestination(item: $receipt) { plan in
                PullsReceiptPage(plan: plan) { dismiss() }
            }
        }
    }
}

struct PullsArchivePage: View {
    let plans: [SavedPullPlan]
    let close: () -> Void
    let openReceipt: (SavedPullPlan) -> Void
    @Environment(PublicStation.self) private var station
    private var save = PullsSave()

    var body: some View {
        let archived = plans.filter { !$0.isCompleted }
        let completed = plans.filter(\.isCompleted)
        PullsLibraryPage {
            if plans.isEmpty {
                Text("Archived plans will appear here.").publicText(PullsStyle.detail)
            }
            if !archived.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    sectionTitle("Archived")
                    ForEach(archived) { plan in
                        archivedRow(plan)
                        PullsHairline()
                    }
                }
            }
            if !completed.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    sectionTitle("Completed")
                    ForEach(completed) { plan in
                        completedRow(plan)
                        PullsHairline()
                    }
                }
            }
            if archived.contains(where: { !$0.goals.isEmpty }) {
                Text("Restoring resumes unfinished goals with your current balance and pity.")
                    .publicText(PullsStyle.detail)
            }
        }
        .pullsPage("Archived plans")
        .pullsSaveFeedback(save)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title.uppercased())
            .publicText(PullsStyle.kicker)
            .accessibilityAddTraits(.isHeader)
            .padding(.vertical, 9)
    }

    private var format: PullsFormat { PullsFormat(region: station.inputs.region) }

    private func archivedRow(_ plan: SavedPullPlan) -> some View {
        let count = plan.goals.count
        let date = plan.archivedAt.map { " · " + format.day($0) } ?? ""
        return HStack(spacing: 12) {
            PullsLibraryIdentity(plan: plan, detail: "\(count) \(count == 1 ? "goal" : "goals") left\(date)")
            if count > 0 {
                Button("Restore") {
                    save.run { await station.restoreLibraryPlan(plan.id) } then: { close() }
                }
                .buttonStyle(PublicKeyStyle(kind: .metal, height: 36, label: PullsStyle.keyLabel, padding: 12,
                                            fillsWidth: false, ink: PullsStyle.green))
                .accessibilityLabel("Restore \(plan.name)")
            }
        }
        .padding(.vertical, 8)
    }

    private func completedRow(_ plan: SavedPullPlan) -> some View {
        Button {
            openReceipt(plan)
        } label: {
            if let receipt = plan.archiveReceipt {
                HStack(spacing: 10) {
                    PullsLibraryIdentity(plan: plan, detail: "\(receipt.completedGoalsSummary) · \(receipt.pullsSpent) pulls")
                    Text(format.day(receipt.completedAt)).publicText(PullsStyle.detail)
                    PullsLibraryChevron()
                }
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
    }
}

struct PullsReceiptPage: View {
    let plan: SavedPullPlan
    let close: () -> Void
    private var save = PullsSave()
    @Environment(PublicStation.self) private var station

    var body: some View {
        PullsLibraryPage {
            if let receipt = plan.archiveReceipt {
                PullsReceiptHero(plan: plan)
                VStack(spacing: 0) {
                    if receipt.landedPity > 0 {
                        PullsLibraryLine(title: "Landed at") {
                            Text("\(receipt.landedPity) pity").publicText(PullsStyle.detail)
                        }
                        PullsHairline()
                    }
                    PullsLibraryLine(title: "Cashback odds at close") {
                        Text(PullsFormat.odds(receipt.finalCashbackProbability)).publicText(PullsStyle.detail)
                    }
                }
            } else {
                PullsLibraryIdentity(plan: plan, detail: pullsLibraryGoalSummary(plan, catalog: station.inputs.catalog))
            }
        } footer: {
            if plan.isCompleted && !plan.completedGoals.isEmpty {
                PullsLibraryKey(title: "Use as template", running: save.running) {
                    save.run { await station.copyLibraryPlan(plan) } then: { close() }
                }
            }
        }
        .pullsPage("Receipt")
        .pullsSaveFeedback(save)
    }
}
