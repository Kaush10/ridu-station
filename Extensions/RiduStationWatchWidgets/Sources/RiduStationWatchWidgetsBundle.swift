import SwiftUI
import WidgetKit

@main
struct RiduStationWatchWidgetsBundle: WidgetBundle {
    var body: some Widget {
        WatchBatteryComplication()
    }
}

struct WatchBatteryComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "StationPublic.WatchBattery", provider: WatchBatteryProvider()) { _ in
            Image(systemName: "battery.75percent")
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Battery")
        .supportedFamilies([.accessoryCircular])
    }
}

nonisolated struct WatchBatteryEntry: TimelineEntry {
    let date: Date
}

nonisolated struct WatchBatteryProvider: TimelineProvider {
    func placeholder(in context: Context) -> WatchBatteryEntry {
        WatchBatteryEntry(date: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (WatchBatteryEntry) -> Void) {
        completion(WatchBatteryEntry(date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchBatteryEntry>) -> Void) {
        completion(Timeline(entries: [WatchBatteryEntry(date: Date())], policy: .never))
    }
}
