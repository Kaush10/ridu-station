import StationCore
import SwiftUI

/// The Battery as every face reads it at one moment.
nonisolated struct BatteryGlance: Hashable {
    let value: Int
    let max: Int
    let fractions: [Double]
    let level: WatchStationSnapshot.Battery.Level
    let fullAt: Date?
    let date: Date

    init(_ battery: WatchStationSnapshot.Battery, at date: Date) {
        value = battery.projectedBattery(at: date)
        max = battery.max
        fractions = battery.bayFillFractions(at: date)
        level = battery.level(at: date)
        fullAt = battery.fullAt
        self.date = date
    }

    var tone: WatchTone { WatchTone(level) }
    var fraction: Double { Swift.min(1, Double(value) / Double(Swift.max(1, max))) }
    var isCharging: Bool { level == .charging || level == .nearCap }

    /// "2h 18m" until full, "Full" or "+12 over".
    var status: String {
        switch level {
        case .charging, .nearCap: fullAt.map { WatchCountdown.precise($0.timeIntervalSince(date)) } ?? "Charging"
        case .full: "Full"
        case .overflow(let points): "+\(points) over"
        }
    }

    /// "3h", "FULL" or "OVER": short enough for the end of a corner gauge.
    var cornerLabel: String {
        switch level {
        case .charging, .nearCap: fullAt.map { WatchCountdown.coarse($0.timeIntervalSince(date)) } ?? ""
        case .full: "FULL"
        case .overflow: "OVER"
        }
    }

    /// When it caps, "14:32", while charging; nil once full.
    var fullTime: String? {
        guard isCharging, let fullAt else { return nil }
        return fullAt.formatted(date: .omitted, time: .shortened)
    }

    var symbol: String {
        switch fraction {
        case ..<0.13: "battery.0percent"
        case ..<0.38: "battery.25percent"
        case ..<0.63: "battery.50percent"
        case ..<0.88: "battery.75percent"
        default: "battery.100percent"
        }
    }

    var accessibilityLabel: String {
        "Battery \(value) of \(max), " + (isCharging ? "full in \(status)" : status)
    }
}

/// Four 60-point bays, lowest first, each a track lit to its share.
struct BayBars: View {
    let fractions: [Double]
    let tint: Color
    var height: CGFloat = 6
    var spacing: CGFloat = 2

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(fractions.indices, id: \.self) { bay in
                WatchColor.track
                    .overlay(alignment: .leading) {
                        GeometryReader { proxy in
                            tint.frame(width: proxy.size.width * fractions[bay])
                                .widgetAccentable()
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: WatchRadius.bay))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// The four bays bent around a circle, starting at twelve o'clock.
struct BayRing: View {
    let fractions: [Double]
    let tint: Color
    var lineWidth: CGFloat = 4
    var gap = 0.025

    var body: some View {
        ZStack {
            ForEach(fractions.indices, id: \.self) { bay in
                let start = Double(bay) / Double(fractions.count) + gap / 2
                let end = Double(bay + 1) / Double(fractions.count) - gap / 2
                Circle().trim(from: start, to: end)
                    .stroke(WatchColor.track, style: StrokeStyle(lineWidth: lineWidth))
                Circle().trim(from: start, to: start + (end - start) * fractions[bay])
                    .stroke(tint, style: StrokeStyle(lineWidth: lineWidth))
                    .widgetAccentable()
            }
        }
        .rotationEffect(.degrees(-90))
        .padding(lineWidth / 2)
        .accessibilityHidden(true)
    }
}
