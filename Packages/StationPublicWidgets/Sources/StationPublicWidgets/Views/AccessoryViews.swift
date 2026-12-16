import StationPublicUI
import StationDesignKit
import SwiftUI

/// iOS tints Lock Screen accessories, so they draw in white and let the vibrancy do the rest.
public struct PublicAccessoryView: View {
    nonisolated public enum Content: Hashable, Sendable {
        case battery, dailyReset, endgame, doubleDrop
    }

    let face: PublicWidgetFace
    let content: Content
    let size: PublicWidgetSize

    public init(face: PublicWidgetFace, content: Content, size: PublicWidgetSize) {
        self.face = face
        self.content = content
        self.size = size
    }

    private var format: PublicWidgetFormat { PublicWidgetFormat() }

    public var body: some View {
        Group {
            switch (content, size) {
            case (.battery, .inline): batteryInline
            case (.battery, .rectangular): batteryRectangle
            case (.battery, _): batteryRing
            case (.dailyReset, _): dailyResetRing
            case (.endgame, _): endgameRectangle
            case (.doubleDrop, .rectangular): doubleDropRectangle
            case (.doubleDrop, _): doubleDropRing
            }
        }
        .containerBackground(for: .widget) { Color.clear }
    }

    private static let lockFigure = PublicTextStyle(20, .semibold, tabular: true, color: WidgetInk.lockInk, maxScale: 1)
    private static let lockCaption = PublicTextStyle(9, .bold, tracking: 0.04, color: WidgetInk.lockDim, maxScale: 1)
    private static let lockTitle = PublicTextStyle(13, .bold, color: WidgetInk.lockInk, maxScale: 1.1)
    private static let lockValue = PublicTextStyle(17, .semibold, tabular: true, color: WidgetInk.lockInk, maxScale: 1.1)
    private static let lockDetail = PublicTextStyle(13, .semibold, tabular: true, color: WidgetInk.lockDim, maxScale: 1.1)

    @ViewBuilder private var batteryRing: some View {
        let battery = face.battery
        if battery.isCapped, let current = battery.current {
            Circle().fill(WidgetInk.lockInk)
                .overlay {
                    VStack(spacing: 0) {
                        Text("\(current)").publicText(Self.lockFigure, color: PublicColor.onLit)
                        Text("FULL").publicText(Self.lockCaption, color: PublicColor.onLit)
                    }
                }
                .padding(4)
                .accessibilityElement()
                .accessibilityLabel("Battery full, \(current)")
        } else {
            let fraction = battery.current.map { Double($0) / Double(max(1, battery.max)) } ?? 0
            ring(fraction: fraction, sweep: 0.75, width: battery.isNearCap(at: face.date) ? 7 : 5)
                .overlay {
                    VStack(spacing: 0) {
                        Text(battery.current.map { "\(battery.isEstimate ? "≈" : "")\($0)" } ?? "—")
                            .publicText(Self.lockFigure)
                        Image(systemName: "battery.75percent").publicText(Self.lockCaption)
                    }
                }
                .accessibilityElement()
                .accessibilityLabel(battery.current.map { "Battery \($0) of \(battery.max)" }
                    ?? (face.proxy == nil ? "Battery, no Proxy linked" : "Battery, sign in with HoYoLAB"))
        }
    }

    private var dailyResetRing: some View {
        let left = face.dailies.resetsAt.timeIntervalSince(face.date)
        let reset = PublicWidgetFormat.closesIn(left)
        return ring(fraction: left / 86_400, sweep: 1, width: 4)
            .overlay {
                VStack(spacing: 0) {
                    Text("\(reset.value)\(reset.unit)").publicText(Self.lockFigure)
                    Text("RESET").publicText(Self.lockCaption)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Dailies reset in \(Self.spoken(reset.value, reset.unit == "h" ? "hour" : "minute"))")
    }

    @ViewBuilder private var doubleDropRing: some View {
        if let drop = face.doubleDrop {
            let days = Int((drop.ends.timeIntervalSince(face.date) / 86_400).rounded(.up))
            ring(fraction: Double(drop.days - drop.elapsedDays) / Double(max(1, drop.days)), sweep: 1, width: 4)
                .overlay {
                    VStack(spacing: 0) {
                        Text("2×").publicText(Self.lockFigure)
                        Text(days == 1 ? "1 DAY" : "\(days) DAYS").publicText(Self.lockCaption)
                    }
                }
                .accessibilityElement()
                .accessibilityLabel("\(drop.name) double drop, \(Self.spoken("\(days)", "day")) left")
        } else {
            ring(fraction: 0, sweep: 1, width: 4)
                .overlay { Text("2×").publicText(Self.lockFigure, color: WidgetInk.lockOff) }
                .accessibilityElement()
                .accessibilityLabel("No double drop running")
        }
    }

    private static func spoken(_ count: String, _ unit: String) -> String { "\(count) \(unit)\(count == "1" ? "" : "s")" }

    private func ring(fraction: Double, sweep: Double, width: CGFloat) -> some View {
        let start = sweep < 1 ? 0.5 - sweep / 2 : 0
        return ZStack {
            Circle().trim(from: start, to: start + sweep)
                .stroke(WidgetInk.lockTrack, style: StrokeStyle(lineWidth: width, lineCap: .round))
            Circle().trim(from: start, to: start + sweep * min(max(fraction, 0), 1))
                .stroke(WidgetInk.lockInk, style: StrokeStyle(lineWidth: width, lineCap: .round))
        }
        .rotationEffect(.degrees(sweep < 1 ? 90 : -90))
        .padding(4 + width / 2)
    }

    @ViewBuilder private var batteryRectangle: some View {
        let battery = face.battery
        VStack(alignment: .leading, spacing: 4) {
            switch battery.reading {
            case .unlinked:
                Text("Battery").publicText(Self.lockTitle)
                Text("—").publicText(Self.lockValue)
                Text(face.proxy == nil ? "Link a proxy in the app" : "Sign in with HoYoLAB").publicText(Self.lockDetail)
            case .live, .estimate:
                let current = "\(battery.isEstimate ? "≈" : "")\(battery.current ?? 0)"
                Text("\(Text(current)) \(Text(lockLine(battery)).foregroundStyle(WidgetInk.lockDim))")
                    .publicText(Self.lockValue)
                    .lineLimit(1)
                lockCells(battery)
                Text(battery.isCapped ? "Capped" : "+1 every 6 min").publicText(Self.lockDetail)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func lockLine(_ battery: PublicWidgetFace.Battery) -> String {
        guard let fullAt = battery.fullAt, !battery.isCapped else { return "of \(battery.max)" }
        return "of \(battery.max) · full \(format.time(fullAt, meridiem: false))"
    }

    private func lockCells(_ battery: PublicWidgetFace.Battery) -> some View {
        let count = 12
        let value = Double(battery.current ?? 0) * Double(count) / Double(max(1, battery.max))
        return HStack(spacing: 2) {
            ForEach(0..<count, id: \.self) { index in
                RoundedRectangle(cornerRadius: WidgetInk.graphRadius)
                    .fill(Double(index + 1) <= value ? WidgetInk.lockInk
                          : Double(index) < value ? WidgetInk.lockPartial : WidgetInk.lockOff)
                    .frame(height: 8)
            }
        }
    }

    @ViewBuilder private var doubleDropRectangle: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let drop = face.doubleDrop {
                Label { Text("2× drops") } icon: { Image(systemName: "bolt.fill") }.publicText(Self.lockTitle)
                Text(drop.name).publicText(Self.lockValue).lineLimit(1)
                Text("Until \(format.weekdayTime(PublicWidgetFormat.closing(drop.ends)))").publicText(Self.lockDetail).lineLimit(1)
            } else {
                Text("2× drops").publicText(Self.lockTitle)
                Text("None running").publicText(Self.lockValue)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var endgameRectangle: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let lead = face.endgame.closingFirst {
                let left = PublicWidgetFormat.closesIn(lead.closes.timeIntervalSince(face.date))
                Text(lead.isAssault ? "Assault" : "Shiyu").publicText(Self.lockTitle)
                Text("Ends in \(left.value) \(left.unit)").publicText(Self.lockValue)
                if let other = face.endgame.other {
                    Text("\(other.isAssault ? "Assault" : "Shiyu") \(PublicWidgetFormat.span(other.closes.timeIntervalSince(face.date), spaced: true))")
                        .publicText(Self.lockDetail)
                }
            } else {
                Text("Endgame").publicText(Self.lockTitle)
                Text("Between cycles").publicText(Self.lockValue)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var batteryInline: some View {
        if let drop = face.doubleDrop {
            Text("2× drops until \(format.weekday(PublicWidgetFormat.closing(drop.ends)))")
        } else if let current = face.battery.current {
            let tail = face.battery.isCapped ? "full" : face.battery.fullAt.map { "full \(format.time($0))" } ?? ""
            Label("\(face.battery.isEstimate ? "≈" : "")\(current) · \(tail)", systemImage: "battery.75percent")
        } else {
            Label("Battery —", systemImage: "battery.0percent")
        }
    }
}
