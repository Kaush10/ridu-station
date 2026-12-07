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
        let anyActive = drops.contains(where: \.isActive)
        VStack(alignment: .leading, spacing: 12) {
            EventsSectionHeader(title: "Double drops", count: anyActive ? nil : "None today")
            PublicSlab(padding: EdgeInsets()) {
                VStack(spacing: 0) {
                    if let lead = drops.first {
                        booster(lead)
                    }
                    ForEach(Array(drops.dropFirst())) { drop in
                        EventsHairline(color: EventsStyle.separator)
                        secondaryRow(drop)
                    }
                }
                .clipShape(.rect(cornerRadius: PublicRadius.slab, style: .continuous))
            }
        }
        .padding(.horizontal, PublicMetric.gutter)
    }

    private func booster(_ drop: EventsBoard.DoubleDrop) -> some View {
        let target = drop.isActive ? drop.window.end : drop.window.start
        let parts = EventsFormat.countdown(target.timeIntervalSince(now))
        let countdown = EventsCountdownText(parts: parts, style: EventsStyle.boosterFigure, unitStyle: EventsStyle.rowUnit)
        let footLayout = typeSize.publicStacks ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                                               : AnyLayout(HStackLayout())
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                ZStack {
                    Text("2×")
                        .publicText(EventsStyle.boosterDrop,
                                    color: drop.isActive ? EventsStyle.activeDrop : EventsStyle.faint)
                        .modifier(DropGlow(lit: drop.isActive))
                }
                .frame(width: 64, height: 64)
                .publicSurface(EventsStyle.boosterSocket)
                .overlay(alignment: .topTrailing) {
                    EventsLamp(lit: drop.isActive)
                        .padding(8)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(drop.name)
                        .publicText(EventsStyle.boosterTitle)
                        .publicLineLimit()
                    if drop.isActive {
                        HStack(spacing: 6) {
                            EventsLamp()
                            Text("\(Text("Active").foregroundStyle(PublicColor.up).fontWeight(.semibold)) · \(bountyLabel(for: drop.drop))")
                                .publicText(PublicType.detail)
                                .publicLineLimit()
                        }
                    } else {
                        Text(bountyLabel(for: drop.drop))
                            .publicText(PublicType.detail)
                            .publicLineLimit()
                    }
                    if typeSize.publicStacks { countdown }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !typeSize.publicStacks { countdown }
            }
            VStack(spacing: 7) {
                chargeBar(drop)
                footLayout {
                    Text(leadingFoot(drop))
                        .publicText(EventsStyle.note)
                        .publicLineLimit()
                    if !typeSize.publicStacks { Spacer(minLength: 8) }
                    Text("\(format.weekdayDay(target)) · \(format.time(target))")
                        .publicText(EventsStyle.note)
                        .publicLineLimit()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 2)
            }
        }
        .padding(16)
        .accessibilityElement(children: .combine)
    }

    private func chargeBar(_ drop: EventsBoard.DoubleDrop) -> some View {
        let cells = 16
        let share = progressShare(drop)
        let exact = share * Double(cells)
        let full = min(cells, Int(exact.rounded(.down)))
        let hasHalf = !drop.isActive && full < cells && (exact - Double(full)) >= 0.25
        return HStack(spacing: 4) {
            ForEach(0..<cells, id: \.self) { index in
                cellFill(index: index, full: full, hasHalf: hasHalf, active: drop.isActive)
                    .frame(height: 16)
                    .clipShape(.rect(cornerRadius: 3))
            }
        }
        .padding(6)
        .publicSurface(.well(radius: 12))
        .accessibilityHidden(true)
    }

    @ViewBuilder private func cellFill(index: Int, full: Int, hasHalf: Bool, active: Bool) -> some View {
        if index < full {
            if active {
                LinearGradient(colors: [PublicColor.liveGreen, PublicColor.lampGreen], startPoint: .top, endPoint: .bottom)
            } else {
                LinearGradient(colors: [PublicColor.text, EventsStyle.chargeCellLitBottom], startPoint: .top, endPoint: .bottom)
            }
        } else if hasHalf && index == full {
            LinearGradient(colors: [EventsStyle.chargeCellMidTop, EventsStyle.chargeCellMidBottom],
                           startPoint: .top, endPoint: .bottom)
        } else {
            PublicColor.lampOff
        }
    }

    private func secondaryRow(_ drop: EventsBoard.DoubleDrop) -> some View {
        let wait = EventsFormat.remaining(drop.window.start.timeIntervalSince(now))
        let figure = PublicFigure(wait.value, unit: wait.unit, style: EventsStyle.rowFigure.colored(PublicColor.detail),
                                  unitStyle: EventsStyle.rowUnit)
        return HStack(spacing: 14) {
            Text("2×")
                .publicText(EventsStyle.secondaryDrop, color: EventsStyle.secondaryDropInk)
                .frame(width: 40, height: 40)
                .publicSurface(EventsStyle.secondarySocket)
            VStack(alignment: .leading, spacing: 2) {
                Text(drop.name)
                    .publicText(PublicType.rowTitle, color: PublicColor.figureDim)
                    .publicLineLimit()
                Text("\(bountyLabel(for: drop.drop)) · \(format.weekdayDay(drop.window.start))")
                    .publicText(PublicType.detail, color: PublicColor.muted)
                    .publicLineLimit()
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

    private func progressShare(_ drop: EventsBoard.DoubleDrop) -> Double {
        if drop.isActive {
            let duration = drop.window.duration
            guard duration > 0 else { return 1 }
            return min(max(drop.window.end.timeIntervalSince(now) / duration, 0), 1)
        }
        let origin = version?.window.start ?? drop.window.start.addingTimeInterval(-14 * 86_400)
        let span = drop.window.start.timeIntervalSince(origin)
        guard span > 0 else { return 0 }
        return min(max(now.timeIntervalSince(origin) / span, 0), 1)
    }

    private func leadingFoot(_ drop: EventsBoard.DoubleDrop) -> String {
        if drop.isActive {
            return "Started \(format.weekdayDay(drop.window.start)) · \(EventsFormat.length(drop.window))"
        }
        if let version {
            return "v\(version.number) went live · \(format.day(version.window.start))"
        }
        return "Charging · \(EventsFormat.length(drop.window))"
    }

    private func bountyLabel(for drop: EventKind.DoubleDrop) -> String {
        switch drop {
        case .areaPatrol: "Advanced Bounty"
        case .combatSimulation: "Data Bounty"
        case .routineCleanup: "Routine Cleanup"
        }
    }

    private struct DropGlow: ViewModifier {
        let lit: Bool

        func body(content: Content) -> some View {
            if lit { content.publicGlow(Color(rgba: 0x39D35399), radius: 4) } else { content }
        }
    }
}
