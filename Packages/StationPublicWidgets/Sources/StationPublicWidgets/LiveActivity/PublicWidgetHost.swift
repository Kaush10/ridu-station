#if os(iOS)
import StationCore
import StationPublicUI
import SwiftUI

public struct PublicWidgetHost: View {
    @Environment(PublicStation.self) private var station
    @Environment(\.scenePhase) private var scenePhase
    private let liveActivity = PublicLiveActivityDriver()

    public init() {}

    public var body: some View {
        let liveActivityOn = station.inputs.notify.liveActivity && station.liveActivitySystemAllowed
        Color.clear
            .task(id: station.widgetSnapshot) {
                if station.widgetSnapshot != nil { PublicWidgetReloader.reload() }
            }
            .onChange(of: station.inputs.fallbackRegion) {
                if station.inputs.uid == nil { PublicWidgetReloader.reload() }
            }
            .task(id: Moment(snapshot: station.widgetSnapshot, minute: station.inputs.now, isOn: liveActivityOn,
                             isActive: scenePhase == .active, isReading: station.inputs.isReading)) {
                guard scenePhase == .active, !station.inputs.isReading, let snapshot = station.widgetSnapshot else { return }
                await liveActivity.sync(snapshot, at: station.now(), isOn: liveActivityOn)
            }
    }

    private struct Moment: Equatable {
        let snapshot: PublicWidgetSnapshot?
        let minute: Date
        let isOn: Bool
        let isActive: Bool
        let isReading: Bool
    }
}
#endif
