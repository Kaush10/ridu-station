import StationCore
import SwiftUI
import WidgetKit

@main
struct RiduStationWatchWidgetsBundle: WidgetBundle {
    var body: some Widget {
        WatchBatteryComplication()
        WatchSmartStackWidget()
        WatchEndgameWidget()
    }
}

struct WatchBatteryComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "StationPublic.WatchBattery", provider: WatchFaceProvider(plan: WatchTimeline.battery)) {
            WatchBatteryFace(entry: $0)
        }
        .configurationDisplayName("Battery")
        .description("Battery Charge, how full each bay is, and when it caps.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
    }
}

struct WatchSmartStackWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "StationPublic.WatchSmartStack",
                            provider: WatchFaceProvider(plan: WatchTimeline.smartStack)) { entry in
            SmartStackFace(snapshot: entry.snapshot, date: entry.date)
                .containerBackground(WatchColor.ground, for: .widget)
        }
        .configurationDisplayName("Station")
        .description("Battery, daily rituals and active double drops.")
        .supportedFamilies([.accessoryRectangular])
    }
}

struct WatchBatteryFace: View {
    let entry: WatchFaceEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .accessoryCorner: BatteryCornerFace(snapshot: entry.snapshot, date: entry.date)
            case .accessoryRectangular: BatteryRectangularFace(snapshot: entry.snapshot, date: entry.date)
            case .accessoryInline: BatteryInlineFace(snapshot: entry.snapshot, date: entry.date)
            default: BatteryCircularFace(snapshot: entry.snapshot, date: entry.date)
            }
        }
        .containerBackground(WatchColor.ground, for: .widget)
    }
}

nonisolated struct WatchFaceEntry: TimelineEntry {
    let date: Date
    let snapshot: WatchStationSnapshot?
}

/// Reads the snapshot the Watch app saved and draws it ahead along a `WatchTimeline` plan.
nonisolated struct WatchFaceProvider: TimelineProvider {
    let plan: @Sendable (WatchStationSnapshot?, Date) -> WatchTimeline.Plan

    private var saved: WatchStationSnapshot? {
        WatchSnapshotStore(appGroupIdentifier: StationPublicStore.appGroupIdentifier(in: .main))?.load()?.withoutArtwork
    }

    func placeholder(in context: Context) -> WatchFaceEntry {
        WatchFaceEntry(date: Date(), snapshot: nil)
    }

    /// The face gallery shows a typical reading rather than an empty one.
    func getSnapshot(in context: Context, completion: @escaping (WatchFaceEntry) -> Void) {
        let now = Date()
        completion(WatchFaceEntry(date: now, snapshot: saved ?? (context.isPreview ? .gallerySample(at: now) : nil)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchFaceEntry>) -> Void) {
        let snapshot = saved
        let plan = plan(snapshot, Date())
        completion(Timeline(entries: plan.dates.map { WatchFaceEntry(date: $0, snapshot: snapshot) },
                            policy: plan.reloadAt.map(TimelineReloadPolicy.after) ?? .never))
    }
}

extension WatchStationSnapshot {
    nonisolated static func gallerySample(at now: Date) -> WatchStationSnapshot {
        let charge = TimeInterval(BatteryReading.secondsPerCharge)
        return WatchStationSnapshot(
            syncedAt: now, proxyName: nil, region: .america,
            battery: Battery(current: 184, max: 240, fullAt: now.addingTimeInterval(56 * charge), observedAt: now),
            dailies: nil,
            weeklies: Weeklies(riduWeekly: nil, lostVoidBounty: nil, notoriousHuntClears: nil, weeklyResetsAt: nil),
            timers: [Deadline(kind: .shiyuDefense(.cleared(rating: .s, frontier: 7, score: 21300)),
                              title: "Shiyu Defense", closesAt: now.addingTimeInterval(56 * 3600)),
                     Deadline(kind: .deadlyAssault(stars: 6, maxStars: 9), title: "Deadly Assault",
                              closesAt: now.addingTimeInterval(42000))],
            uid: GameUID(rawValue: "1000000001"))
    }
}

struct WatchEndgameWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "StationPublic.WatchEndgame",
                            provider: WatchFaceProvider(plan: WatchTimeline.smartStack)) { entry in
            WatchEndgameComplication(entry: entry)
                .containerBackground(WatchColor.ground, for: .widget)
        }
        .configurationDisplayName("Endgame")
        .description("Deadly Assault and Shiyu Defense.")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular])
    }
}

private struct WatchEndgameComplication: View {
    let entry: WatchFaceEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.showsWidgetContainerBackground) private var hasBackground

    var body: some View {
        WatchEndgameFace(snapshot: entry.snapshot, date: entry.date,
                         layout: family == .accessoryCircular ? .circle : hasBackground ? .stack : .rectangle,
                         monochrome: mode != .fullColor)
    }
}
