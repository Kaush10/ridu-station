import StationCore
import StationDesignKit
import SwiftUI

struct EventsInstrument: View {
    let board: EventsBoard
    let now: Date
    let format: EventsFormat
    let timeline: EventsTimeline?
    let versionArt: URL?
    let expanded: Bool
    var onPick: (PlayheadItem) -> Void = { _ in }
    @Environment(\.stationTypography) private var typography
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let version = board.version { versionRow(version) }
            if let next = board.deadlines.first { hero(next) }
            if expanded {
                if let timeline {
                    PlayheadStrip(lanes: timeline.lanes, domain: timeline.domain, now: now, ticks: timeline.ticks, onPick: onPick)
                        .padding(EdgeInsets(top: 18, leading: PublicMetric.gutter, bottom: 0, trailing: PublicMetric.gutter))
                }
            } else {
                if let timeline {
                    EventsPatchTrack(timeline: timeline, now: now, pip: board.deadlines.first)
                        .padding(EdgeInsets(top: 18, leading: PublicMetric.gutter, bottom: 0, trailing: PublicMetric.gutter))
                }
                // The medium drawer does not scroll. Three rows of accessibility text overflow a small phone and take
                // the expanded detent with them.
                let later = board.deadlines.dropFirst().prefix(typeSize.isAccessibilitySize ? 1 : 3)
                if !later.isEmpty { upNext(Array(later)) }
            }
        }
        .padding(.bottom, 4)
    }

    private func versionRow(_ version: EventsBoard.Version) -> some View {
        HStack(spacing: 12) {
            CRTArt(versionArt, focus: UnitPoint(x: 0.78, y: 0.5), radius: 10, depth: .strip)
                .frame(width: 42, height: 42)
                .padding(3)
                .publicSurface(.well(radius: 13))
            VStack(alignment: .leading, spacing: 3) {
                Text(EventsFormat.versionKicker(version)).publicText(EventsStyle.kicker).contentTransition(.numericText())
                Text(version.name).publicText(EventsStyle.versionTitle).publicLineLimit()
            }
        }
        .padding(EdgeInsets(top: 14, leading: PublicMetric.gutter, bottom: 0, trailing: PublicMetric.gutter))
        .accessibilityElement(children: .combine)
    }

    private func hero(_ deadline: EventsBoard.Deadline) -> some View {
        let layout = typeSize.publicStacks ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                                           : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            EventsCountdownText(parts: EventsFormat.countdown(deadline.at.timeIntervalSince(now)), style: EventsStyle.heroFigure,
                                unitStyle: EventsStyle.heroUnit, color: deadline.isUrgent ? PublicColor.amber : PublicColor.text)
            VStack(alignment: .leading, spacing: 3) {
                Text("NEXT DEADLINE").publicText(EventsStyle.kicker)
                Text(EventsFormat.deadlineTitle(deadline)).publicText(EventsStyle.deadlineTitle).publicLineLimit()
                Text(format.deadlineWhen(deadline.at)).publicText(PublicType.detail).publicLineLimit()
            }
        }
        .frame(minHeight: 58)
        .padding(EdgeInsets(top: 18, leading: PublicMetric.gutter, bottom: 0, trailing: PublicMetric.gutter))
        .accessibilityElement(children: .combine)
    }

    private func upNext(_ deadlines: [EventsBoard.Deadline]) -> some View {
        PublicWell(padding: EdgeInsets(top: 4, leading: 14, bottom: 4, trailing: 14), radius: 16) {
            VStack(spacing: 0) {
                ForEach(Array(deadlines.enumerated()), id: \.offset) { index, deadline in
                    if index > 0 { EventsHairline(color: EventsStyle.hairline) }
                    HStack(spacing: 12) {
                        Text("\(Text(EventsFormat.deadlineTitle(deadline)))\(Text("  \(format.weekdayTime(deadline.at))").font(typography.font(EventsStyle.upNextDetail, scale: scale)).foregroundStyle(PublicColor.muted))")
                            .publicText(PublicType.rowTitle)
                            .publicLineLimit()
                            .frame(maxWidth: .infinity, alignment: .leading)
                        EventsCountdownText(parts: EventsFormat.countdown(deadline.at.timeIntervalSince(now)),
                                            style: EventsStyle.upNextFigure, unitStyle: EventsStyle.rowUnit)
                    }
                    .padding(.vertical, 6)
                    .frame(minHeight: PublicMetric.tap)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(EdgeInsets(top: 18, leading: PublicMetric.gutter, bottom: 0, trailing: PublicMetric.gutter))
    }
}

struct EventsCountdownText: View {
    let parts: [EventsFormat.Part]
    let style: PublicTextStyle
    let unitStyle: PublicTextStyle
    var color: Color?
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    @Environment(\.stationTypography) private var typography

    var body: some View {
        parts.enumerated().reduce(Text("")) { text, item in
            let digits = Text(item.element.value)
                .font(typography.font(style, scale: scale))
                .tracking(style.size * min(scale, style.maxScale) * style.tracking)
                .foregroundStyle(color ?? style.color)
            let unit = Text(item.offset < parts.count - 1 ? "\(item.element.unit) " : item.element.unit)
                .font(typography.font(unitStyle, scale: scale))
                .foregroundStyle(unitStyle.color)
            return Text("\(text)\(digits)\(unit)")
        }
        .lineLimit(1)
        .fixedSize()
        .publicRoll(parts)
    }
}

struct EventsPatchTrack: View {
    let timeline: EventsTimeline
    let now: Date
    let pip: EventsBoard.Deadline?

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { box in
                let width = box.size.width
                ZStack(alignment: .topLeading) {
                    PublicSurface(shape: .rounded(7), paints: [.vertical([(0x4A4D53FF, 0), (0x33363BFF, 0.5), (0x24262AFF, 1)])],
                                  shadows: [.inset(0, 1, 0, 0, 0xFFFFFF38), .inset(0, -1, 0, 0, 0x0000004D),
                                            .outer(0, 0, 0, 1, 0x000000FF), .outer(0, 3, 6, 0, 0x00000080)])
                        .equatable()
                        .frame(width: width, height: 14)
                        .offset(y: 8)
                    let elapsed = max(14, x(now, width).rounded())
                    PublicSurface(shape: .rounded(7), paints: [.vertical([(0xFFFFFFFF, 0), (0xE6E8EBFF, 0.5), (0xBFC3C8FF, 1)])],
                                  shadows: [.inset(0, 1, 0, 0, 0xFFFFFFFF), .outer(0, 0, 10, 0, 0xFFFFFF33)])
                        .equatable()
                        .id(elapsed)
                        .frame(width: elapsed, height: 14)
                        .offset(y: 8)
                    ForEach(timeline.ticks, id: \.date) { tick in
                        Color(rgba: 0x0B0C0EB3)
                            .frame(width: 1, height: 14)
                            .overlay(alignment: .trailing) { Color(rgba: 0xFFFFFF14).frame(width: 1).offset(x: 1) }
                            .offset(x: x(tick.date, width).rounded(), y: 8)
                    }
                    if let pip {
                        PublicSurface(shape: .capsule, paints: [.solid(pip.isUrgent ? PublicColor.amber : PublicColor.figureDim)],
                                      shadows: [.inset(0, 1, 0, 0, 0xFFFFFF80), .outer(0, 0, 0, 2, 0x1C1D20FF)]
                                        + (pip.isUrgent ? [.outer(0, 0, 8, 0, 0xFFB4008C)] : []))
                            .equatable()
                            .frame(width: 8, height: 8)
                            .offset(x: x(pip.at, width) - 4, y: 11)
                    }
                    PublicSurface(shape: .rounded(2), paints: [.solid(PublicColor.white)],
                                  shadows: [.outer(0, 0, 0, 1, 0x0B0C0E80), .outer(0, 0, 8, 0, 0xFFFFFF80)])
                        .equatable()
                        .frame(width: 3, height: 30)
                        .offset(x: x(now, width) - 1.5)
                }
            }
            .frame(height: 30)
            GeometryReader { box in
                ZStack(alignment: .topLeading) {
                    ForEach(Array(timeline.ruler.enumerated()), id: \.offset) { index, tick in
                        Text(tick.label)
                            .publicText(EventsStyle.ruler)
                            .fixedSize()
                            .frame(width: 0, alignment: index == 0 ? .leading : .center)
                            .offset(x: x(tick.date, box.size.width))
                    }
                }
            }
            .frame(height: 14)
        }
        .accessibilityElement()
        .accessibilityLabel("Version timeline")
    }

    private func x(_ date: Date, _ width: CGFloat) -> CGFloat {
        let span = timeline.domain.upperBound.timeIntervalSince(timeline.domain.lowerBound)
        guard span > 0 else { return 0 }
        return width * min(max(date.timeIntervalSince(timeline.domain.lowerBound) / span, 0), 1)
    }
}
