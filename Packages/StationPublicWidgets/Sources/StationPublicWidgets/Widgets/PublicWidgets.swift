#if os(iOS)
import ActivityKit
import StationCore
import StationDesignKit
import StationPublicUI
import SwiftUI
import WidgetKit

nonisolated public struct PublicWidgetEntry: TimelineEntry {
    public let date: Date
    public let face: PublicWidgetFace
}

nonisolated struct PublicWidgetProvider: AppIntentTimelineProvider {
    let kind: PublicWidgetKind

    func placeholder(in context: Context) -> PublicWidgetEntry {
        entry(PublicWidgetSource.live(), uid: nil, family: context.family, at: Date())
    }

    func snapshot(for configuration: PublicProxyIntent, in context: Context) async -> PublicWidgetEntry {
        entry(PublicWidgetSource.live(), uid: configuration.proxy?.uid, family: context.family, at: Date())
    }

    func timeline(for configuration: PublicProxyIntent, in context: Context) async -> Timeline<PublicWidgetEntry> {
        let source = PublicWidgetSource.live()
        let uid = configuration.proxy?.uid
        let entries = PublicWidgetTimeline.faces(kind, source, uid: uid, family: context.family, from: Date())
            .map { PublicWidgetEntry(date: $0.date, face: $0) }
        return Timeline(entries: entries, policy: .atEnd)
    }

    private func entry(_ source: PublicWidgetSource, uid: GameUID?, family: WidgetFamily, at date: Date) -> PublicWidgetEntry {
        PublicWidgetEntry(date: date, face: PublicWidgetBoard.face(source, uid: uid, at: date, kind: kind, family: family))
    }
}

struct PublicWidgetEntryView: View {
    let kind: PublicWidgetKind
    let entry: PublicWidgetEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        PublicWidgetFaceView(kind: kind, face: entry.face, size: size)
            .widgetURL(PublicWidgetLinks.url(for: kind, size: size, face: entry.face))
    }

    private var size: PublicWidgetSize {
        switch family {
        case .systemMedium: .medium
        case .systemLarge, .systemExtraLarge: .large
        case .accessoryCircular: .circular
        case .accessoryRectangular: .rectangular
        case .accessoryInline: .inline
        default: .small
        }
    }
}

public struct PublicBatteryWidget: Widget {
    public init() {}

    public var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: PublicWidgetKind.battery.rawValue, intent: PublicProxyIntent.self,
                               provider: PublicWidgetProvider(kind: .battery)) { entry in
            PublicWidgetEntryView(kind: .battery, entry: entry)
        }
        .configurationDisplayName("Battery")
        .description("Battery to cap, today's dailies and your play.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular,
                            .accessoryInline])
        .contentMarginsDisabled()
    }
}

public struct PublicDailyWeeklyWidget: Widget {
    public init() {}

    public var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: PublicWidgetKind.dailyWeekly.rawValue, intent: PublicProxyIntent.self,
                               provider: PublicWidgetProvider(kind: .dailyWeekly)) { entry in
            PublicWidgetEntryView(kind: .dailyWeekly, entry: entry)
        }
        .configurationDisplayName("Daily / Weekly")
        .description("Today's four dailies, this week's three, and when each resets.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular])
        .contentMarginsDisabled()
    }
}

public struct PublicEndgameEventsWidget: Widget {
    public init() {}

    public var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: PublicWidgetKind.endgameEvents.rawValue, intent: PublicProxyIntent.self,
                               provider: PublicWidgetProvider(kind: .endgameEvents)) { entry in
            PublicWidgetEntryView(kind: .endgameEvents, entry: entry)
        }
        .configurationDisplayName("Endgame / Events")
        .description("Deadly Assault and Shiyu Defense clocks, and the events still to claim.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
        .contentMarginsDisabled()
    }
}

public struct PublicDoubleDropWidget: Widget {
    public init() {}

    public var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: PublicWidgetKind.doubleDrop.rawValue, intent: PublicProxyIntent.self,
                               provider: PublicWidgetProvider(kind: .doubleDrop)) { entry in
            PublicWidgetEntryView(kind: .doubleDrop, entry: entry)
        }
        .configurationDisplayName("Double drop")
        .description("The running 2× drop and the days it has left.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular])
    }
}

public struct PublicLiveActivityWidget: Widget {
    public init() {}

    public var body: some WidgetConfiguration {
        ActivityConfiguration(for: PublicLiveActivity.self) { context in
            PublicLiveActivityContent(parts: PublicLiveActivityParts(state: context.state, isStale: context.isStale))
                .widgetURL(PublicWidgetLinks.url(for: context.state.content))
        } dynamicIsland: { context in
            let parts = PublicLiveActivityParts(state: context.state, isStale: context.isStale)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { LiveIcon(parts: parts) }
                DynamicIslandExpandedRegion(.trailing) { LiveFigure(parts: parts) }
                DynamicIslandExpandedRegion(.center) { LiveHeadline(parts: parts) }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 14) {
                        LiveBar(parts: parts)
                        LiveFooter(parts: parts)
                    }
                }
            } compactLeading: {
                PublicLiveActivityCompact(parts: parts, side: .leading)
            } compactTrailing: {
                PublicLiveActivityCompact(parts: parts, side: .trailing)
            } minimal: {
                PublicLiveActivityCompact(parts: parts, side: .minimal)
            }
            .widgetURL(PublicWidgetLinks.url(for: context.state.content))
        }
        .supplementalActivityFamilies([.small])
    }
}

/// `.small` is the family Apple Watch asks for; everything else is the Lock Screen card.
private struct PublicLiveActivityContent: View {
    let parts: PublicLiveActivityParts
    @Environment(\.activityFamily) private var family

    var body: some View {
        switch family {
        case .small:
            PublicLiveActivitySmall(parts: parts)
                .activityBackgroundTint(PublicColor.black)
        default:
            PublicLiveActivityCard(parts: parts)
                .overlay {
                    ContainerRelativeShape()
                        .strokeBorder(parts.isCapped ? LiveInk.red.opacity(0.2) : PublicColor.white.opacity(0x14 / 255))
                }
                .activityBackgroundTint(LiveInk.card)
                .activitySystemActionForegroundColor(PublicColor.text)
        }
    }
}
#endif
