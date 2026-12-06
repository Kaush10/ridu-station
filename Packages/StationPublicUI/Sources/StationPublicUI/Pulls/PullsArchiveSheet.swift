import StationCore
import StationDesignKit
import SwiftUI

struct PullsArchiveSheet: View {
    let plans: [SavedPullPlan]
    @Environment(PublicStation.self) private var station

    var body: some View {
        let format = PullsFormat(region: station.inputs.region)
        StationDrawer(.heroPeek) {
            StationDisplayHeading("Archived Plans", size: 28)
            if plans.isEmpty {
                Text("Archived plans will appear here.").publicText(PullsStyle.detail)
            }
            ForEach(plans) { plan in
                VStack(alignment: .leading, spacing: 6) {
                    Text(plan.name).publicText(PullsStyle.cardTitle)
                    if let receipt = plan.archiveReceipt {
                        if !receipt.completedGoalsSummary.isEmpty {
                            Text(receipt.completedGoalsSummary).publicText(PullsStyle.body)
                        }
                        Text("\(receipt.pullsSpent) pulls · \(format.day(receipt.completedAt))")
                            .publicText(PullsStyle.detail)
                        if receipt.landedPity > 0 {
                            Text("Landed at \(receipt.landedPity) pity · \(PullsFormat.odds(receipt.finalCashbackProbability)) with cashback")
                                .publicText(PullsStyle.muted)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .publicSurface(.drawerGroup(radius: 14))
            }
        }
    }
}
