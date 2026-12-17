import StationCore
import SwiftUI

enum WatchPage: String, Hashable {
    case today, weeklies, endgame
}

/// Three pages on the Digital Crown: Today, Weeklies, Endgame. Nothing until the iPhone has synced once.
struct StationPages: View {
    let station: WatchStation
    @State private var page = WatchPage.launchPage

    var body: some View {
        NavigationStack {
            if let snapshot = station.state.snapshot {
                TabView(selection: $page) {
                    TodayPage(station: station, snapshot: snapshot).tag(WatchPage.today)
                    WeekliesPage(snapshot: snapshot).tag(WatchPage.weeklies)
                    EndgamePage(snapshot: snapshot).tag(WatchPage.endgame)
                }
                .tabViewStyle(.verticalPage)
            } else {
                UnsyncedPage()
            }
        }
    }
}

extension WatchPage {
    static var launchPage: WatchPage {
        #if DEBUG
        requested ?? .today
        #else
        .today
        #endif
    }
}
