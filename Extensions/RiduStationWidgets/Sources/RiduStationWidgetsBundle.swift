import AppIntents
import StationPublicWidgets
import SwiftUI
import WidgetKit

@main
struct RiduStationWidgetsBundle: WidgetBundle {
    var body: some Widget {
        PublicBatteryWidget()
        PublicDailyWeeklyWidget()
        PublicEndgameEventsWidget()
        PublicDoubleDropWidget()
        PublicLiveActivityWidget()
    }
}

/// The Proxy picker's intent and entity live in the package; the extension names the package so App Intents finds them.
struct RiduStationWidgetsIntents: AppIntentsPackage {
    static var includedPackages: [any AppIntentsPackage.Type] { [StationPublicWidgetsIntents.self] }
}
