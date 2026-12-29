#if os(iOS)
import StationCore
import StationPublicUI
import SwiftUI

public struct PublicWidgetHost: View {
    @Environment(PublicStation.self) private var station
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("station.live.battery") private var battery = true
    @AppStorage("station.live.endgame") private var endgame = true
    @AppStorage("station.live.bonus") private var bonus = true
    @State private var clearedWhileOff = false
    private let liveActivity = PublicLiveActivityDriver()

    public init() {}

    public var body: some View {
        let liveActivityOn = station.inputs.notify.liveActivity && station.liveActivitySystemAllowed
        Color.clear
            .task(id: station.widgetSnapshot) {
                if station.widgetSnapshot != nil { PublicWidgetReloader.reload() }
            }
            .task(id: liveActivityOn && endgame ? station.widgetSnapshot?.selected?.endgame?.assault : nil) {
                guard liveActivityOn, endgame, let cycle = station.widgetSnapshot?.selected?.endgame?.assault,
                      cycle.closes > station.now() else { return }
                await WidgetLibrary().preparePortrait(for: cycle.runs?.first, in: station.inputs.catalog)
            }
            .onChange(of: station.inputs.fallbackRegion) {
                if station.inputs.uid == nil { PublicWidgetReloader.reload() }
            }
            .task(id: Moment(snapshot: station.widgetSnapshot, minute: liveActivityOn ? station.inputs.now : .distantPast,
                             isOn: liveActivityOn, isActive: scenePhase == .active, isReading: station.inputs.isReading,
                             switches: [battery, endgame, bonus])) {
                guard scenePhase == .active, !station.inputs.isReading, let snapshot = station.widgetSnapshot else { return }
                if !liveActivityOn && clearedWhileOff { return }
                if liveActivityOn { clearedWhileOff = false }
                let now = station.now()
                await liveActivity.sync(snapshot, at: now, isOn: liveActivityOn,
                                        battery: battery, endgame: endgame, bonus: bonus)
                if !Task.isCancelled && !liveActivityOn { clearedWhileOff = true }
            }
    }

    private struct Moment: Equatable {
        let snapshot: PublicWidgetSnapshot?
        let minute: Date
        let isOn: Bool
        let isActive: Bool
        let isReading: Bool
        let switches: [Bool]
    }
}
#endif
