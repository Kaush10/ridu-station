import StationPublicUI
import StationDesignKit
import SwiftUI
import WidgetKit

public struct PublicBatteryWidgetView: View {
    let face: PublicWidgetFace
    let size: PublicWidgetSize
    @Environment(\.publicFrozenClock) private var frozen

    public init(face: PublicWidgetFace, size: PublicWidgetSize) {
        self.face = face
        self.size = size
    }

    private var battery: PublicWidgetFace.Battery { face.battery }
    private var format: PublicWidgetFormat { PublicWidgetFormat() }

    public var body: some View {
        Group {
            switch size {
            case .large: large
            case .medium: medium
            default: small
            }
        }
        .widgetSlab(size)
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("BATTERY").publicText(WidgetType.kicker)
                Spacer(minLength: 6)
                WidgetLampStrip(dailies: face.dailies)
            }
            figure(WidgetType.figure, unit: WidgetType.unit, compact: true).padding(.top, 4)
            line(compact: true).padding(.top, 2)
            Spacer(minLength: 6)
            WidgetCellMeter(meter: battery.meter)
        }
    }

    private var medium: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("BATTERY").publicText(WidgetType.kicker)
                    figure(WidgetType.figure, unit: WidgetType.unit).padding(.top, 4)
                    line(compact: false).padding(.top, 2)
                }
                Spacer(minLength: 0)
                Link(destination: PublicWidgetLinks.dailies) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("DAILIES").publicText(WidgetType.kicker)
                        WidgetBulbList(dailies: face.dailies).padding(.top, 8)
                    }
                    .frame(width: 120, alignment: .leading)
                    .contentShape(.rect)
                }
            }
            Spacer(minLength: 10)
            WidgetCellMeter(meter: battery.meter)
        }
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("BATTERY").publicText(WidgetType.kicker)
                Spacer()
                if let next = battery.nextChargeAt {
                    Text("+1 in \(WidgetClock.text(from: face.date, to: next, frozen: frozen))").publicText(WidgetType.quiet)
                }
            }
            HStack(alignment: .lastTextBaseline) {
                figure(WidgetType.figureLarge, unit: WidgetType.unitLarge)
                Spacer()
                largeClock
            }
            .padding(.top, 6)
            WidgetCellMeter(meter: battery.meter, cellHeight: 22).padding(.top, 10)
            largeBulbs.padding(.top, 12)
            Spacer(minLength: 10)
            if let activity = face.activity {
                WidgetActivityWell(activity: activity)
            }
        }
    }

    @ViewBuilder private var largeClock: some View {
        VStack(alignment: .trailing, spacing: 2) {
            if let since = battery.cappedSince {
                Text("Capped since").publicText(WidgetType.quiet)
                Text(format.time(since)).publicText(WidgetType.fullAt, color: PublicColor.down)
            } else if let fullAt = battery.fullAt {
                Text("Full at").publicText(WidgetType.quiet)
                Text(format.time(fullAt)).publicText(WidgetType.fullAt)
            } else {
                Text(face.proxy == nil ? "Link a proxy" : "Sign in with HoYoLAB").publicText(WidgetType.quiet)
            }
        }
    }

    private var largeBulbs: some View {
        let bulbs = face.dailies.bulbs
        return HStack(spacing: 6) {
            ForEach(Array(bulbs.enumerated()), id: \.offset) { index, bulb in
                if index > 0 {
                    WidgetWire(lit: bulbs[index - 1].done && bulb.done).frame(minWidth: 4)
                }
                HStack(spacing: 6) {
                    WidgetLamp(tone: bulb.done ? .green : .off, size: 8)
                    Text(bulb.name)
                        .publicText(WidgetType.bulbSmall, color: bulb.done ? WidgetInk.bulbLit : PublicColor.muted)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(face.dailies.spokenDetails)
    }

    @ViewBuilder private func figure(_ style: PublicTextStyle, unit: PublicTextStyle, compact: Bool = false) -> some View {
        let max = "\u{2009}/\(battery.max)"
        if let current = battery.current {
            PublicFigure(battery.isEstimate ? "≈\(current)" : "\(current)",
                         unit: battery.isEstimate && compact ? nil : max, style: style, unitStyle: unit,
                         color: battery.isCapped ? PublicColor.down : nil)
        } else {
            PublicFigure("—", unit: max, style: style.colored(WidgetInk.dash), unitStyle: unit)
        }
    }

    @ViewBuilder private func line(compact: Bool) -> some View {
        switch battery.reading {
        case .unlinked:
            Text(compact ? (face.proxy == nil ? "Link a proxy" : "Sign in with HoYoLAB") : "Sign in with HoYoLAB to start").publicText(WidgetType.line).lineLimit(1)
        case .live, .estimate:
            if let since = battery.cappedSince {
                Text("Capped since \(format.time(since))").publicText(WidgetType.line, color: PublicColor.down).lineLimit(1)
            } else if let fullAt = battery.fullAt, let next = battery.nextChargeAt, !compact {
                Text("Full \(format.time(fullAt)) · +1 in \(WidgetClock.text(from: face.date, to: next, frozen: frozen))")
                    .publicText(WidgetType.line).lineLimit(1)
            } else if let fullAt = battery.fullAt {
                Text("Full \(format.time(fullAt))").publicText(WidgetType.line).lineLimit(1)
            }
        }
    }
}

struct WidgetActivityWell: View {
    @Environment(\.widgetRenderingMode) private var mode
    let activity: PublicWidgetFace.Activity

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Play activity").publicText(WidgetType.rowTitle)
                Spacer()
                Text("\(activity.activeDays) of \(activity.days) days").publicText(WidgetType.activityCount)
            }
            HStack(spacing: 0) {
                ForEach(Array(activity.months.enumerated()), id: \.offset) { index, month in
                    if index > 0 { Spacer(minLength: 0) }
                    Text(month).publicText(WidgetType.month)
                }
            }
            .padding(.trailing, 8)
            WidgetActivityGrid(columns: activity.columns, fullColor: mode == .fullColor)
                .frame(height: 82)
            HStack(spacing: 12) {
                legend(.done, "All done")
                legend(.coreDone, "Core done")
                legend(.off, "Unobserved")
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 11)
        .widgetWell(radius: 12, fullColor: mode == .fullColor)
    }

    private func legend(_ state: ActivityLampState, _ title: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: PublicRadius.indicator)
                .fill(WidgetInk.activity(state, fullColor: mode == .fullColor))
                .frame(width: 8, height: 8)
            Text(title).publicText(WidgetType.legend)
        }
    }
}

struct WidgetActivityGrid: View {
    let columns: [[ActivityLampState?]]
    let fullColor: Bool

    var body: some View {
        Canvas { context, size in
            let count = CGFloat(max(1, columns.count))
            let step = min(12, size.width / count)
            let cell = step - 2
            for (column, days) in columns.enumerated() {
                for (row, day) in days.enumerated() {
                    guard let day else { continue }
                    let rect = CGRect(x: CGFloat(column) * step, y: CGFloat(row) * 12, width: cell, height: 10)
                    let color = WidgetInk.activity(day, fullColor: fullColor)
                    context.fill(Path(roundedRect: rect, cornerRadius: 2.5), with: .color(color))
                }
            }
        }
        .accessibilityHidden(true)
    }
}
