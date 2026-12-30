import StationCore
import StationDesignKit
import SwiftUI

struct TodayEventSheet: View {
    let query: String?
    @Environment(PublicStation.self) private var station

    var body: some View {
        let inputs = station.inputs
        let event = if let query { EventsBoard.event(query, in: inputs) } else { station.todayBoard.activeNow.rail.first }
        StationDrawer(.heroPeek) {
            if let event {
                content(event, now: inputs.now, catalog: inputs.catalog)
            } else if inputs.events == nil {
                EventDetailLoading().stationHero()
            } else {
                Text("This event left the feed.")
                    .publicText(PublicType.detail)
                    .stationHero()
            }
        } footer: {
            if let event {
                EventDetailClaimFooter(event: event)
            }
        }
    }

    @ViewBuilder private func content(_ event: PublicEventRow, now: Date, catalog: PublicCatalog) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            CRTArt(event.cover, radius: 17, depth: .hero)
                .padding(3)
                .frame(height: 199)
                .publicSurface(.drawerTile(radius: 20))
            Text(event.name)
                .publicText(PublicTextStyle(26, .bold, tracking: -0.02))
                .fixedSize(horizontal: false, vertical: true)
            TodayEventTime(event: event, now: now)
            EventRewards(rewards: event.rewards, catalog: catalog,
                         claimControl: event.isClaimable ? EventClaimControl(claimed: event.isClaimed) {
                             Task { await station.setClaimed(!event.isClaimed, eventID: event.id) }
                         } : nil)
        }
        .stationHero()
        if !event.summary.isEmpty {
            Text(event.summary)
                .publicText(PublicTextStyle(15, color: PublicColor.detail))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct TodayEventTime: View {
    let event: PublicEventRow
    let now: Date

    var body: some View {
        let format = TodayFormat()
        let left = max(0, event.ends.timeIntervalSince(now))
        let span = max(1, event.ends.timeIntervalSince(event.starts))
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("TIME LEFT").publicText(PublicTextStyle(10.5, .bold, tracking: 0.12, color: PublicColor.detail))
                    figure(left)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Ends \(format.weekdayMonthDay(event.ends))").publicText(PublicType.rowTitle)
                    Text("\(format.time(event.ends)) · began \(format.monthDay(event.starts))")
                        .publicText(PublicTextStyle(13, tabular: true, color: PublicColor.muted))
                }
                .padding(.bottom, 3)
            }
            TodayEventTrack(elapsed: min(1, max(0, 1 - left / span)))
        }
        .padding(EdgeInsets(top: 14, leading: 14, bottom: 12, trailing: 14))
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(.well(radius: 16))
        .accessibilityElement(children: .combine)
    }

    private func figure(_ left: TimeInterval) -> some View {
        let minutes = Int(left) / 60
        let parts: [(String, String)] = minutes >= 1440 ? [("\(minutes / 1440)", "d"), (" \(minutes / 60 % 24)", "h")]
            : minutes >= 60 ? [("\(minutes / 60)", "h"), (" \(minutes % 60)", "m")] : [("\(minutes)", "m")]
        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                Text(part.0).publicText(Self.figure)
                Text(part.1).publicText(PublicType.unitLarge)
            }
        }
        .contentTransition(.numericText(countsDown: true))
    }

    static let figure = PublicTextStyle(34, .bold, expanded: true, tracking: -0.02, tabular: true, maxScale: 1.2)
}

struct TodayEventTrack: View {
    let elapsed: Double
    /// How far the playhead stands past the layout's top and bottom. A canvas can't draw outside its own frame.
    private static let overhang: CGFloat = 3

    var body: some View {
        Canvas { context, size in
            context.translateBy(x: 0, y: Self.overhang)
            let track = CGRect(x: 0, y: 3, width: size.width, height: 6)
            context.fill(Path(roundedRect: track, cornerRadius: 3), with: .color(PublicColor.white.opacity(0.08)))
            let x = (size.width * elapsed).rounded()
            if x > 0 {
                context.fill(Path(roundedRect: CGRect(x: 0, y: 3, width: x, height: 6), cornerRadius: 3),
                             with: .linearGradient(Gradient(colors: [PublicColor.dimMetal, PublicColor.machined]),
                                                   startPoint: CGPoint(x: 0, y: 3), endPoint: CGPoint(x: 0, y: 9)))
            }
            let head = CGRect(x: min(max(0, x - 1.5), size.width - 3), y: -Self.overhang, width: 3, height: 18)
            context.fill(Path(roundedRect: head, cornerRadius: 2), with: .color(.white))
        }
        .frame(height: 18)
        .padding(.vertical, -Self.overhang)
        .accessibilityHidden(true)
    }
}
