import StationCore
import SwiftUI

enum WatchPage: String, Hashable {
    case today, weeklies, timers
}

/// Three pages on the Digital Crown: Today, Weeklies, Timers. Nothing until the iPhone has synced once.
struct StationPages: View {
    let station: WatchStation
    @State private var page = WatchPage.launchPage

    var body: some View {
        NavigationStack {
            if let snapshot = station.state.snapshot {
                TabView(selection: $page) {
                    TodayPage(station: station, snapshot: snapshot).tag(WatchPage.today)
                    WeekliesPage(weeklies: snapshot.weeklies).tag(WatchPage.weeklies)
                    TimersPage(snapshot: snapshot).tag(WatchPage.timers)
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
