import StationCore
import StationDesignKit
import SwiftUI

struct PullsCompletionSheet: View {
    let plan: SavedPullPlan
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var seated = false
    @State private var showingReceipt = false
    @Environment(PublicStation.self) private var station
    @State private var priorPlan: UUID?
    @State private var creatingPlan = false

    var body: some View {
        StationNavigationDrawer(prefersFull: showingReceipt, heroHeight: 560) {
            PullsLibraryPage {
                if let receipt = plan.archiveReceipt {
                    PullsReceiptHero(plan: plan)
                        .scaleEffect(reduceMotion || seated ? 1 : 0.982)
                        .opacity(seated ? 1 : 0.55)
                    VStack(spacing: 0) {
                        PullsLibraryLine(title: "Landed at") {
                            Text("\(receipt.landedPity) pity").publicText(PullsStyle.detail)
                        }
                        PullsHairline()
                        Button {
                            showingReceipt = true
                        } label: {
                            PullsLibraryLine(title: "Saved in archived plans") {
                                Text("View receipt").publicText(PullsStyle.detail)
                                PullsLibraryChevron()
                            }
                        }
                        .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
                        PullsHairline()
                    }
                }
            } footer: {
                PullsLibraryKey(title: "New plan") {
                    priorPlan = station.libraryPlanner.activePlanID
                    creatingPlan = true
                }
            }
            .pullsPage("Plan complete")
            .navigationDestination(isPresented: $showingReceipt) {
                PullsReceiptPage(plan: plan) { dismiss() }
            }
        }
        .sheet(isPresented: $creatingPlan, onDismiss: {
            if station.libraryPlanner.activePlanID != priorPlan { dismiss() }
        }) {
            PullsPlanEditor(entry: .new, plan: nil)
        }
        .sensoryFeedback(PublicHaptics.claimLand, trigger: seated) { _, seated in seated }
        .task {
            guard !seated, plan.archiveReceipt != nil else { return }
            await Task.yield()
            withAnimation(PublicMotion.reducedToFade(TodayMotion.pace(PublicMotion.deckMorph), reduceMotion)) {
                seated = true
            }
        }
    }
}

struct PullsReceiptHero: View {
    let plan: SavedPullPlan
    @Environment(PublicStation.self) private var station

    var body: some View {
        if let receipt = plan.archiveReceipt {
            let format = PullsFormat(region: station.inputs.region)
            VStack(spacing: 6) {
                PullsLibraryAvatar(plan: plan, size: 78)
                Text(plan.name).publicText(PublicTextStyle(24, .bold))
                    .accessibilityAddTraits(.isHeader)
                if !receipt.completedGoalsSummary.isEmpty {
                    Text(receipt.completedGoalsSummary).publicText(PullsStyle.body.colored(PullsStyle.green))
                }
                Text("\(format.day(receipt.completedAt)) · \(receipt.pullsSpent) pulls spent")
                    .publicText(PullsStyle.detail)
                    .padding(.top, 5)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(18)
            .publicSurface(.well(radius: 16))
        }
    }
}
