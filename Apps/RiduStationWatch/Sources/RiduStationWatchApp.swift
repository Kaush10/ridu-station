import SwiftUI

@main
struct RiduStationWatchApp: App {
    @State private var station = WatchStation.launch()

    var body: some Scene {
        WindowGroup {
            StationPages(station: station)
        }
    }
}
