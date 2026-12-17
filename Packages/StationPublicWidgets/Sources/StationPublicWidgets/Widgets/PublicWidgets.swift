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
    let preset: StationPreset?
    let image: CGImage?
}

nonisolated struct PublicWidgetProvider: AppIntentTimelineProvider {
    let kind: PublicWidgetKind

    func placeholder(in context: Context) -> PublicWidgetEntry {
        entry(PublicWidgetSource.live(), intent: nil, family: context.family)
    }

    func snapshot(for configuration: PublicProxyIntent, in context: Context) async -> PublicWidgetEntry {
        entry(PublicWidgetSource.live(), intent: configuration, family: context.family)
    }

    func timeline(for configuration: PublicProxyIntent, in context: Context) async -> Timeline<PublicWidgetEntry> {
        let source = PublicWidgetSource.live()
        let first = entry(source, intent: configuration, family: context.family)
        let entries = PublicWidgetTimeline.faces(kind, source, uid: first.face.proxy?.uid, family: context.family, from: first.date)
            .map { PublicWidgetEntry(date: $0.date, face: $0, preset: first.preset, image: first.image) }
        return Timeline(entries: entries, policy: .atEnd)
    }

    func entry(_ source: PublicWidgetSource, intent: PublicProxyIntent?, family: WidgetFamily,
               library: WidgetLibrary = WidgetLibrary(), at now: Date = Date()) -> PublicWidgetEntry {
        let face = PublicWidgetBoard.face(source, uid: intent?.proxy?.uid, at: now)
        let preset = library.resolve(id: intent?.preset?.id, uid: face.proxy?.uid, kind: kind)
        let size = Self.widgetSize(for: family)
        let image = size.backdropMaxPixelSize > 0 && PublicWidgetFaceView.showsArt(preset: preset, face: face)
            ? library.image(for: preset, size: size)
            : nil
        return PublicWidgetEntry(date: face.date, face: face, preset: preset, image: image)
    }

    static func widgetSize(for family: WidgetFamily) -> PublicWidgetSize {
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

struct PublicWidgetEntryView: View {
    let kind: PublicWidgetKind
    let entry: PublicWidgetEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        PublicWidgetFaceView(kind: kind, face: entry.face, size: size, preset: entry.preset,
                             image: entry.image, monochrome: mode != .fullColor, liveClock: true)
            .containerBackground(for: .widget) { Color.clear }
            .widgetURL(kind == .station ? PublicWidgetLinks.battery : PublicWidgetLinks.endgame)
    }

    private var size: PublicWidgetSize {
        PublicWidgetProvider.widgetSize(for: family)
    }
}

public struct StationWidget: Widget {
    public init() {}

    public var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: PublicWidgetKind.station.rawValue, intent: PublicProxyIntent.self,
                               provider: PublicWidgetProvider(kind: .station)) { entry in
            PublicWidgetEntryView(kind: .station, entry: entry)
        }
        .configurationDisplayName("Station")
        .description("Battery, daily rituals and weekly progress.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
        .contentMarginsDisabled()
    }
}

public struct EndgameWidget: Widget {
    public init() {}

    public var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: PublicWidgetKind.endgame.rawValue, intent: PublicProxyIntent.self,
                               provider: PublicWidgetProvider(kind: .endgame)) { entry in
            PublicWidgetEntryView(kind: .endgame, entry: entry)
        }
        .configurationDisplayName("Endgame")
        .description("Deadly Assault and Shiyu Defense progress and deadlines.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
        .contentMarginsDisabled()
    }
}

public struct PublicLiveActivityWidget: Widget {
    public init() {}

    public var body: some WidgetConfiguration {
        ActivityConfiguration(for: PublicLiveActivity.self) { context in
            PublicLiveActivityContent(parts: PublicLiveActivityParts(state: context.state, isStale: context.isStale, date: Date()))
                .widgetURL(PublicWidgetLinks.url(for: context.state.content))
        } dynamicIsland: { context in
            let parts = PublicLiveActivityParts(state: context.state, isStale: context.isStale, date: Date())
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { PublicLiveActivityCompact(parts: parts, side: .leading) }
                DynamicIslandExpandedRegion(.trailing) { PublicLiveActivityCompact(parts: parts, side: .trailing) }
                DynamicIslandExpandedRegion(.bottom) {
                    PublicLiveActivityCard(parts: parts, expanded: true)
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
    @Environment(\.isActivityFullscreen) private var fullscreen

    var body: some View {
        switch family {
        case .small:
            PublicLiveActivityCard(parts: parts, small: true)
                .activityBackgroundTint(PublicColor.black)
        default:
            PublicLiveActivityCard(parts: parts, standby: fullscreen)
                .overlay {
                    ContainerRelativeShape()
                        .strokeBorder(parts.isCapped ? PublicColor.sidebarCobalt.opacity(0.2) : PublicColor.white.opacity(0x14 / 255))
                }
                .activityBackgroundTint(PublicColor.recess)
                .activitySystemActionForegroundColor(PublicColor.text)
        }
    }
}
#endif
