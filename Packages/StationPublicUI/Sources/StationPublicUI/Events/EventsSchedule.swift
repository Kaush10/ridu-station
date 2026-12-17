import StationCore
import StationDesignKit
import SwiftUI

struct EventsDoubleDropsSection: View {
    let drops: [EventsBoard.DoubleDrop]
    let version: EventsBoard.Version?
    let now: Date
    let format: EventsFormat
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let lead = drops.first {
            VStack(alignment: .leading, spacing: 12) {
                EventsSectionHeader(title: "Double drops", count: lead.isActive ? nil : "None today")
                DoubleDropCard(drop: lead, versionStart: version?.window.start) {
                    ForEach(drops.dropFirst()) { drop in
                        EventsHairline(color: EventsStyle.separator)
                        secondaryRow(drop)
                    }
                }
            }
            .padding(.horizontal, PublicMetric.gutter)
        }
    }

    private func secondaryRow(_ drop: EventsBoard.DoubleDrop) -> some View {
        let wait = EventsFormat.remaining(drop.target.timeIntervalSince(now))
        let figure = PublicFigure(wait.value, unit: wait.unit, style: EventsStyle.rowFigure.colored(PublicColor.detail),
                                  unitStyle: EventsStyle.rowUnit)
        return HStack(spacing: 14) {
            Text("2×")
                .publicText(EventsStyle.secondaryDrop, color: EventsStyle.secondaryDropInk)
                .frame(width: 40, height: 40)
                .publicSurface(EventsStyle.secondarySocket)
            VStack(alignment: .leading, spacing: 2) {
                DropTitle(drop: drop, secondary: true)
                HStack(spacing: 6) {
                    if drop.isActive { EventsLamp() }
                    Text("\(drop.bounty) · \(format.weekdayDay(drop.target))")
                        .publicText(PublicType.detail, color: PublicColor.muted)
                        .publicLineLimit()
                }
                if typeSize.publicStacks { figure }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !typeSize.publicStacks { figure.frame(minWidth: 48, alignment: .trailing) }
        }
        .padding(.leading, 28)
        .padding(.trailing, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 62)
        .accessibilityElement(children: .combine)
    }
}

private extension EventsBoard.DoubleDrop {
    var target: Date { isActive ? window.end : window.start }

    var bounty: String {
        switch drop {
        case .areaPatrol, .routineCleanup: "Advanced Bounty"
        case .combatSimulation: "Data Bounty"
        }
    }
}

private struct DropTitle: View {
    let drop: EventsBoard.DoubleDrop
    var secondary = false
    @Environment(PublicStation.self) private var station

    var body: some View {
        HStack(spacing: 5) {
            if station.inputs.remoteArt {
                OfficialIcon(url: EventsArt.activityIcon(drop.drop), size: secondary ? 19 : 22)
                    .accessibilityHidden(true)
            }
            Text(drop.name)
                .publicText(secondary ? PublicType.rowTitle : EventsStyle.boosterTitle,
                            color: secondary ? PublicColor.figureDim : PublicColor.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct DoubleDropCard<Footer: View>: View {
    let drop: EventsBoard.DoubleDrop
    var versionStart: Date?
    @ViewBuilder let footer: () -> Footer
    @Environment(PublicStation.self) private var station

    var body: some View {
        let now = station.inputs.now
        let start = drop.isActive ? drop.window.start : versionStart ?? drop.window.start.addingTimeInterval(-14 * 86_400)
        let parts = EventsFormat.countdown(drop.target.timeIntervalSince(now))
        PublicSlab(padding: EdgeInsets()) {
            VStack(spacing: 0) {
                VStack(spacing: 14) {
                    HStack(spacing: 14) {
                        badge
                        ViewThatFits(in: .horizontal) {
                            row(parts, style: EventsStyle.boosterFigure)
                            row(parts, style: EventsStyle.railFigure)
                            VStack(alignment: .leading, spacing: 5) {
                                activity
                                countdown(parts, style: EventsStyle.boosterFigure)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    EventsSpanBar(start: start, end: drop.target, now: now)
                }
                .padding(16)
                .accessibilityElement(children: .combine)
                footer()
            }
        }
    }

    private func row(_ parts: [EventsFormat.Part], style: PublicTextStyle) -> some View {
        HStack(spacing: 8) {
            activity
            Spacer(minLength: 0)
            countdown(parts, style: style)
        }
    }

    private func countdown(_ parts: [EventsFormat.Part], style: PublicTextStyle) -> some View {
        EventsCountdownText(parts: parts, style: style, unitStyle: EventsStyle.rowUnit)
            .accessibilityLabel(drop.isActive ? "Time left" : "Starts in")
            .accessibilityValue(parts.map { $0.value + $0.unit }.joined(separator: " "))
    }

    private var activity: some View {
        VStack(alignment: .leading, spacing: 3) {
            DropTitle(drop: drop)
            HStack(spacing: 6) {
                if drop.isActive { EventsLamp() }
                Text(drop.bounty).publicText(PublicType.detail).publicLineLimit()
            }
        }
    }

    private var badge: some View {
        Text("2×")
            .publicText(EventsStyle.boosterDrop, color: drop.isActive ? EventsStyle.activeDrop : EventsStyle.faint)
            .publicGlow(drop.isActive ? Color(rgba: 0x39D35399) : .clear, radius: 4)
            .frame(width: 64, height: 64)
            .publicSurface(EventsStyle.boosterSocket)
    }
}
