import StationDesignKit
import SwiftUI

struct PullsHistoryEmpty: View {
    @Environment(PublicStation.self) private var station
    let importHistory: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "clock.arrow.circlepath")
                    .fixedPublicFont(.symbol(24, .medium))
                    .foregroundStyle(PublicColor.detail)
                    .accessibilityHidden(true)
                Text("Signal Search").publicText(PullsStyle.kicker)
                Text("No pulls yet")
                    .publicText(PullsStyle.sectionTitle)
                    .accessibilityAddTraits(.isHeader)
                Text("Import your in-game history to see your pulls in one place.")
                    .publicText(PullsStyle.detail)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .publicSurface(.well(radius: 14))

            VStack(alignment: .leading, spacing: 8) {
                Text("Get a Signal Search link").publicText(PullsStyle.rowTitle)
                Text("Open Signal Search history in the game and copy its link. You can review the pulls before adding them here.")
                    .publicText(PullsStyle.detail)
                    .fixedSize(horizontal: false, vertical: true)
                PullsPasteKey(title: "Paste Signal Search link") { link in
                    importHistory()
                    station.importPulls(link)
                }
                Text(PullsImportBoard.privateLinkNote)
                    .publicText(PullsStyle.muted)
                    .frame(maxWidth: .infinity)
            }
            .padding(16)
            .publicSurface(.slab())
        }
    }
}
