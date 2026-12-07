import StationCore
import StationDesignKit
import SwiftUI

public struct SidebarBatteryView: View {
    public let battery: SidebarBattery
    @Environment(\.locale) private var locale

    public init(battery: SidebarBattery) {
        self.battery = battery
    }

    public init(_ reading: BatteryReading, now: Date) {
        self.battery = SidebarBattery(reading, now: now)
    }

    public var body: some View {
        let timing = battery.timing.text(locale: locale, timeZone: NSTimeZone.default)
        let accessibilitySummary = timing.isEmpty
            ? "\(battery.current)\(battery.countDetail)"
            : "\(battery.current)\(battery.countDetail), \(timing)"
        VStack(spacing: 7) {
            track
            HStack(spacing: 6) {
                SidebarBatteryGlyph(backup: battery.state.usesBackupIcon, ink: battery.state.ink)
                    .frame(width: 16, height: 16)
                    .accessibilityHidden(true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        countText.publicLineLimit()
                        Spacer(minLength: 4)
                        timingText(timing)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        countText.publicLineLimit()
                        timingText(timing)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .publicText(PublicTextStyle(13, tabular: true, color: PublicColor.muted))
            .frame(minHeight: 16)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Battery Charge")
        .accessibilityValue(accessibilitySummary)
        .accessibilityIdentifier("sidebar.battery")
    }

    @ViewBuilder private func timingText(_ timing: String) -> some View {
        if !timing.isEmpty {
            Text(timing)
                .foregroundStyle(battery.state.usesAccentTiming ? battery.state.ink : PublicColor.muted)
                .publicLineLimit()
        }
    }

    private var countText: Text {
        let current = Text("\(battery.current)").foregroundStyle(PublicColor.text).fontWeight(.semibold)
        if let estimate = battery.estimateDetail {
            let overflow = Text(estimate).foregroundStyle(battery.state.ink)
            return Text("\(current) · \(overflow)")
        }
        return Text("\(current)\(battery.countDetail)")
    }

    private var track: some View {
        HStack(spacing: 4) {
            ForEach(battery.chambers.indices, id: \.self) { index in
                let fill = battery.chambers[index]
                GeometryReader { geometry in
                    let slot = RoundedRectangle(cornerRadius: PublicRadius.indicator)
                    slot.fill(PublicColor.sidebarChamber)
                        .overlay {
                            slot.fill(.linearGradient(colors: [PublicColor.black.opacity(0.7), .clear],
                                                      startPoint: .top, endPoint: .bottom))
                        }
                        .background(alignment: .bottom) {
                            slot.fill(PublicColor.white.opacity(0.07)).offset(y: 1)
                        }
                        .overlay(alignment: .leading) {
                            if fill > 0 {
                                slot.fill(.linearGradient(colors: battery.state.track,
                                                          startPoint: .leading, endPoint: .trailing))
                                    .frame(width: geometry.size.width * fill)
                            }
                        }
                }
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

private extension SidebarBattery.State {
    var ink: Color {
        switch self {
        case .green: PublicColor.sidebarGreen
        case .amber: PublicColor.sidebarAmber
        case .cobalt: PublicColor.sidebarCobalt
        case .crimson: PublicColor.sidebarCrimson
        }
    }

    var track: [Color] {
        switch self {
        case .green: PublicColor.sidebarGreenTrack
        case .amber: PublicColor.sidebarAmberTrack
        case .cobalt: PublicColor.sidebarCobaltTrack
        case .crimson: PublicColor.sidebarCrimsonTrack
        }
    }
}

private struct SidebarBatteryGlyph: View {
    let backup: Bool
    let ink: Color

    var body: some View {
        Canvas { context, size in
            var context = context
            context.scaleBy(x: size.width / 24, y: size.height / 24)
            let body = backup ? CGRect(x: 2.5, y: 5, width: 19, height: 16) : CGRect(x: 6, y: 5, width: 12, height: 17)
            context.stroke(Path(roundedRect: body, cornerRadius: 3.5), with: .color(ink), lineWidth: 2)

            let nubs = backup
                ? [CGRect(x: 5.75, y: 2, width: 4, height: 3), CGRect(x: 14.25, y: 2, width: 4, height: 3)]
                : [CGRect(x: 9.5, y: 1.5, width: 5, height: 3)]
            for nub in nubs {
                context.fill(Path(roundedRect: nub, cornerRadius: 1), with: .color(ink))
            }

            if backup {
                for x in [5.25, 7.75, 10.25] {
                    context.fill(Path(roundedRect: CGRect(x: x, y: 9, width: 1.5, height: 8), cornerRadius: 0.6),
                                 with: .color(ink))
                }
            }

            let bolt = Path { path in
                if backup {
                    path.move(to: CGPoint(x: 17.8, y: 8))
                    path.addLines([CGPoint(x: 13.6, y: 13.4), CGPoint(x: 16.1, y: 13.4),
                                   CGPoint(x: 15, y: 18), CGPoint(x: 19, y: 12.4), CGPoint(x: 16.5, y: 12.4)])
                } else {
                    path.move(to: CGPoint(x: 13.6, y: 7.5))
                    path.addLines([CGPoint(x: 8.9, y: 14.2), CGPoint(x: 11.8, y: 14.2),
                                   CGPoint(x: 10.4, y: 19.5), CGPoint(x: 15.1, y: 12.6), CGPoint(x: 12.2, y: 12.6)])
                }
                path.closeSubpath()
            }
            context.fill(bolt, with: .color(ink))
        }
    }
}
