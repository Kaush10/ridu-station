#if DEBUG
import StationCore
import StationDesignKit
import StationPublicUI
import SwiftUI
import WidgetKit

public struct PublicWidgetLab: View {
    nonisolated public enum Page: String, CaseIterable, Sendable {
        case battery, dailyEndgame = "daily-endgame", statesSmall = "states-small", statesMedium = "states-medium"
        case lock, liveLock = "live-lock", liveIsland = "live-island"
    }

    let pages: [Page]
    @State private var today: PublicWidgetSnapshot?
    @State private var paused: PublicWidgetSnapshot?

    public init(page: Page? = nil) {
        pages = page.map { [$0] } ?? Page.allCases
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if let today, let paused {
                    ForEach(pages, id: \.self) { page in
                        LabPage(page: page, today: today, paused: paused)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .scrollIndicators(.hidden)
        .background(PublicColor.ground)
        .preferredColorScheme(.dark)
        .task {
            today = await Self.snapshot(.today)
            paused = await Self.snapshot(.widgetsPaused)
        }
    }

    static func snapshot(_ scene: PublicFixtureScene) async -> PublicWidgetSnapshot? {
        guard let services = try? PublicFixture.services(for: scene) else { return nil }
        let station = PublicStation(services: services)
        await station.start()
        await station.publishWidgetFacts()
        return PublicWidgetSnapshot.read(from: services.storeFolder)
    }
}

nonisolated enum LabMoment {
    static func at(_ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        EventTime.WallClock(year: 2026, month: 12, day: day, hour: hour, minute: minute, second: second)!
            .instant(atUTCOffset: ServerRegion.america.utcOffsetSeconds)
    }

    static let morning = at(4, 9, 41)
    static let paused = at(4, 12, 53)
    static let nearCap = at(4, 14, 41)
    static let capped = at(4, 15, 29)
    static let cappedFor = at(4, 15, 47, 40)
}

private struct LabPage: View {
    private static let lockCardRadius: CGFloat = 26
    private static let phoneRadius: CGFloat = 44

    let page: PublicWidgetLab.Page
    let today: PublicWidgetSnapshot
    let paused: PublicWidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).publicText(PublicType.kicker)
            switch page {
            case .battery:
                tile(.battery, .small, today, LabMoment.morning)
                tile(.battery, .medium, today, LabMoment.morning)
                tile(.battery, .large, today, LabMoment.morning)
            case .dailyEndgame:
                HStack(spacing: 24) {
                    tile(.dailyWeekly, .small, today, LabMoment.morning)
                    tile(.endgameEvents, .small, today, LabMoment.morning)
                }
                tile(.dailyWeekly, .medium, today, LabMoment.morning)
                tile(.endgameEvents, .medium, today, LabMoment.morning)
            case .statesSmall:
                HStack(spacing: 24) {
                    tile(.battery, .small, nil, LabMoment.morning)
                    tile(.battery, .small, paused, LabMoment.paused)
                }
                tile(.battery, .small, today, LabMoment.capped)
            case .statesMedium:
                tile(.battery, .medium, nil, LabMoment.morning)
                tile(.battery, .medium, paused, LabMoment.paused)
                tile(.battery, .medium, today, LabMoment.capped)
            case .lock:
                lockScreen
            case .liveLock:
                ForEach(Array(activities.enumerated()), id: \.offset) { _, activity in
                    PublicLiveActivityCard(parts: activity.parts)
                        .background(LiveInk.card, in: RoundedRectangle(cornerRadius: Self.lockCardRadius, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: Self.lockCardRadius, style: .continuous)
                                .strokeBorder(activity.parts.isCapped ? LiveInk.red.opacity(0.2) : PublicColor.white.opacity(0.08))
                        }
                        .environment(\.publicFrozenClock, activity.at)
                }
            case .liveIsland:
                island
            }
        }
    }

    private var title: String {
        switch page {
        case .battery: "BATTERY · 1D3O-1"
        case .dailyEndgame: "DAILY / WEEKLY · ENDGAME / EVENTS · 1D3O-1"
        case .statesSmall, .statesMedium: "STATES · NO PROXY · PAUSED READ · CAPPED · 1L8X-1"
        case .lock: "LOCK SCREEN · 1GNP-1"
        case .liveLock, .liveIsland: "LIVE ACTIVITY · 1GXK-1"
        }
    }

    private func tile(_ kind: PublicWidgetKind, _ size: PublicWidgetSize, _ snapshot: PublicWidgetSnapshot?,
                      _ at: Date) -> some View {
        let source = PublicWidgetSource(snapshot: snapshot, fallbackRegion: .america)
        let face = PublicWidgetBoard.face(source, at: at, kind: kind, family: size == .large ? .systemLarge : nil)
        return PublicWidgetFaceView(kind: kind, face: face, size: size)
            .frame(width: size.points.width, height: size.points.height)
            .background { PublicSurface.slab() }
            .clipShape(RoundedRectangle(cornerRadius: PublicRadius.slab, style: .continuous))
            .environment(\.publicFrozenClock, at)
    }

    private func accessory(_ kind: PublicWidgetKind, _ size: PublicWidgetSize, _ snapshot: PublicWidgetSnapshot?,
                           _ at: Date) -> some View {
        let source = PublicWidgetSource(snapshot: snapshot, fallbackRegion: .america)
        return PublicWidgetFaceView(kind: kind, face: PublicWidgetBoard.face(source, at: at), size: size)
            .frame(width: size.points.width, height: size.points.height, alignment: .leading)
            .environment(\.publicFrozenClock, at)
    }

    private var lockScreen: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 2) {
                accessory(.battery, .circular, today, LabMoment.morning)
                accessory(.battery, .circular, today, LabMoment.nearCap)
                accessory(.battery, .circular, today, LabMoment.capped)
                accessory(.dailyWeekly, .circular, today, LabMoment.morning)
                accessory(.doubleDrop, .circular, today, LabMoment.morning)
            }
            HStack(spacing: 16) {
                accessory(.battery, .rectangular, today, LabMoment.morning)
                accessory(.doubleDrop, .rectangular, today, LabMoment.morning)
            }
            HStack(spacing: 16) {
                accessory(.endgameEvents, .rectangular, today, LabMoment.morning)
                accessory(.battery, .rectangular, paused, LabMoment.paused)
            }
            HStack(spacing: 16) {
                accessory(.battery, .circular, nil, LabMoment.morning)
                accessory(.battery, .rectangular, nil, LabMoment.morning)
            }
            accessory(.battery, .inline, today, LabMoment.morning)
            accessory(.battery, .inline, today, LabMoment.at(9, 9, 41))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PublicSurface(shape: .rounded(PublicRadius.slab), paints: [.vertical([(0x2A3442FF, 0), (0x10141BFF, 1)])]))
    }

    private struct Activity {
        let parts: PublicLiveActivityParts
        let at: Date
    }

    private var activities: [Activity] {
        let later = PublicLiveActivityPlan.due(today, at: LabMoment.paused)
        let morning = PublicLiveActivityPlan.due(today, at: LabMoment.morning)
        guard let battery = later.first(where: { $0.content.kind == .battery }),
              let drop = morning.first(where: { $0.content.kind == .doubleDrop }),
              let endgame = morning.first(where: { $0.content.kind == .endgame }) else { return [] }
        return [Activity(parts: .init(state: battery, isStale: false), at: LabMoment.paused),
                Activity(parts: .init(state: battery, isStale: true), at: LabMoment.cappedFor),
                Activity(parts: .init(state: drop, isStale: false), at: LabMoment.morning),
                Activity(parts: .init(state: endgame, isStale: false), at: LabMoment.morning)]
    }

    private var island: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(activities.prefix(2).enumerated()), id: \.offset) { _, activity in
                PublicLiveActivityCard(parts: activity.parts)
                    .background(PublicColor.black, in: RoundedRectangle(cornerRadius: Self.phoneRadius, style: .continuous))
                    .environment(\.publicFrozenClock, activity.at)
            }
            ForEach(Array(activities.enumerated()), id: \.offset) { _, activity in
                HStack(spacing: 16) {
                    HStack {
                        PublicLiveActivityCompact(parts: activity.parts, side: .leading)
                        Spacer()
                        PublicLiveActivityCompact(parts: activity.parts, side: .trailing)
                    }
                    .padding(.horizontal, 12)
                    .frame(width: 250, height: 37)
                    .background(PublicColor.black, in: Capsule())
                    PublicLiveActivityCompact(parts: activity.parts, side: .minimal)
                        .frame(width: 37, height: 37)
                        .background(PublicColor.black, in: Circle())
                }
                .environment(\.publicFrozenClock, activity.at)
            }
        }
    }
}
#endif
