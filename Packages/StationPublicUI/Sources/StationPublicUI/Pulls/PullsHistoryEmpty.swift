import StationDesignKit
import SwiftUI

struct PullsHistoryEmpty: View {
    let importHistory: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "clock.arrow.circlepath")
                .fixedPublicFont(.symbol(24, .medium))
                .foregroundStyle(PublicColor.detail)
                .accessibilityHidden(true)
            Text("Signal Search").publicText(PullsStyle.kicker)
            Text("No pulls yet")
                .publicText(PullsStyle.sectionTitle)
                .accessibilityAddTraits(.isHeader)
            Text("Bring in a UIGF file or a private Signal Search link. Review pulls before saving.")
                .publicText(PullsStyle.detail)
                .fixedSize(horizontal: false, vertical: true)
            LitKey("Import history", fillsWidth: true, action: importHistory)
                .padding(.top, 8)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(.well(radius: 14))
    }
}
