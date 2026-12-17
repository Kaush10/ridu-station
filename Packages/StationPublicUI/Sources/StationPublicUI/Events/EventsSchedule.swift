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
            DropBadge(drop: drop, secondary: true)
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

private struct DropBadge: View {
    let drop: EventsBoard.DoubleDrop
    var secondary = false
    @Environment(PublicStation.self) private var station

    var body: some View {
        let size: CGFloat = secondary ? 40 : 64
        PublicRemoteImage(station.inputs.remoteArt ? EventsArt.activityIcon(drop.drop) : nil, fit: true) {
            Image(systemName: drop.drop == .combatSimulation ? "scope" : "opticaldisc")
                .fixedPublicFont(.symbol(secondary ? 20 : 30, .medium))
                .foregroundStyle(PublicColor.detail)
        }
        .padding(secondary ? 5 : 8)
        .frame(width: size, height: size)
        .publicSurface(secondary ? EventsStyle.secondarySocket : EventsStyle.boosterSocket)
        .accessibilityHidden(true)
    }
}

private struct DropTitle: View {
    let drop: EventsBoard.DoubleDrop
    var secondary = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text("2×")
                .publicText(secondary ? EventsStyle.secondaryDrop : EventsStyle.boosterDrop,
                            color: drop.isActive ? EventsStyle.activeDrop : PublicColor.muted)
                .fixedSize()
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
                        DropBadge(drop: drop)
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
}
