import StationPublicUI
import StationDesignKit
import SwiftUI
import WidgetKit

nonisolated public enum PublicWidgetSize: String, CaseIterable, Hashable, Sendable {
    case small, medium, large, circular, rectangular, inline

    /// iPhone 18 Pro points.
    public var points: CGSize {
        switch self {
        case .small: CGSize(width: 170, height: 170)
        case .medium: CGSize(width: 364, height: 170)
        case .large: CGSize(width: 364, height: 382)
        case .circular: CGSize(width: 72, height: 72)
        case .rectangular: CGSize(width: 172, height: 76)
        case .inline: CGSize(width: 234, height: 26)
        }
    }
}

nonisolated enum WidgetInk {
    static let graphRadius: CGFloat = 1.5
    static let bulbLit = rgb(0xC8CACD)
    static let dash = rgb(0x5E6166)
    static let amberLamp = rgb(0xFFB020)
    static let month = rgb(0x6E7076)
    static let hairline = PublicColor.white.opacity(0x14 / 255)
    static let lockInk = PublicColor.white.opacity(0xEB / 255)
    static let lockDim = PublicColor.white.opacity(0x99 / 255)
    static let lockTrack = PublicColor.white.opacity(0x40 / 255)
    static let lockOff = PublicColor.white.opacity(0x33 / 255)
    static let lockPartial = PublicColor.white.opacity(0x80 / 255)

    // Tinted and Clear remap opaque colors to the same ink. Encode progress in alpha as well.
    static func activity(_ state: ActivityLampState, fullColor: Bool) -> Color {
        switch state {
        case .done: fullColor ? PublicColor.lampGreen : PublicColor.white
        case .coreDone: fullColor ? PublicColor.lampGreenDim : PublicColor.white.opacity(0.55)
        case .off: fullColor ? PublicColor.lampOff : lockTrack
        }
    }

    static func rgb(_ hex: UInt32, _ alpha: Double = 1) -> Color {
        Color(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
              blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }
}

nonisolated enum WidgetType {
    static let kicker = PublicTextStyle(11, .bold, tracking: 0.1, color: PublicColor.muted, maxScale: 1.1)
    static let figure = PublicTextStyle(40, .bold, expanded: true, tracking: -0.02, tabular: true, maxScale: 1)
    static let figureLarge = PublicTextStyle(52, .bold, expanded: true, tracking: -0.02, tabular: true, maxScale: 1)
    static let figureMid = PublicTextStyle(26, .bold, expanded: true, tracking: -0.02, tabular: true, maxScale: 1)
    static let unit = PublicTextStyle(13, .bold, color: PublicColor.muted, maxScale: 1)
    static let unitLarge = PublicTextStyle(14, .bold, color: PublicColor.muted, maxScale: 1)
    static let line = PublicTextStyle(12, .medium, tabular: true, color: PublicColor.detail, maxScale: 1.15)
    static let quiet = PublicTextStyle(12, .medium, tabular: true, color: PublicColor.muted, maxScale: 1.15)
    static let count = PublicTextStyle(12, .semibold, tabular: true, color: PublicColor.detail, maxScale: 1.15)
    static let rowTitle = PublicTextStyle(12, .semibold, color: WidgetInk.bulbLit, maxScale: 1.15)
    static let rowValue = PublicTextStyle(12, .bold, tabular: true, maxScale: 1.15)
    static let bulb = PublicTextStyle(12, .medium, color: WidgetInk.bulbLit, maxScale: 1.15)
    static let bulbSmall = PublicTextStyle(11, .medium, color: WidgetInk.bulbLit, maxScale: 1.15)
    static let headline = PublicTextStyle(15, .semibold, maxScale: 1.1)
    static let rating = PublicTextStyle(15, .bold, maxScale: 1)
    static let fullAt = PublicTextStyle(17, .semibold, tabular: true, maxScale: 1.1)
    static let stars = PublicTextStyle(13, .regular, tracking: 0.08, maxScale: 1)
    static let legend = PublicTextStyle(10.5, .medium, color: PublicColor.muted, maxScale: 1.1)
    static let month = PublicTextStyle(10, .medium, color: WidgetInk.month, maxScale: 1.1)
    static let activityCount = PublicTextStyle(11, .medium, tabular: true, color: PublicColor.muted, maxScale: 1.1)
}

struct WidgetLamp: View {
    @Environment(\.widgetRenderingMode) private var mode
    enum Tone { case green, amber, off }

    let tone: Tone
    var size: CGFloat = 7

    var body: some View {
        Group {
            if mode != .fullColor {
                Circle().fill(tone == .off ? WidgetInk.lockTrack : PublicColor.white)
                    .widgetAccentable(tone != .off)
            } else {
                fullColorLamp
            }
        }
        .frame(width: size, height: size)
    }

    @ViewBuilder private var fullColorLamp: some View {
        switch tone {
        case .green:
            PublicSurface(shape: .capsule, paints: [.solid(PublicColor.lampGreen)],
                          shadows: [.inset(0, 1, 0, 0, 0xFFFFFF80), .outer(0, 0, 0, 2, 0x0B0C0EFF),
                                    .outer(0, 0, 8, 0, 0x39D3538C)])
        case .amber:
            PublicSurface(shape: .capsule, paints: [.solid(WidgetInk.amberLamp)],
                          shadows: [.inset(0, 1, 0, 0, 0xFFFFFF80), .outer(0, 0, 8, 0, 0xFFB02099)])
        case .off:
            PublicSurface(shape: .capsule, paints: [.solid(PublicColor.unlit)], shadows: [.outer(0, 0, 0, 2, 0x0B0C0EFF)])
        }
    }
}

struct WidgetLampStrip: View {
    let dailies: PublicWidgetFace.Dailies

    var body: some View {
        let lit = dailies.bulbs.map(\.done)
        HStack(spacing: 0) {
            ForEach(Array(lit.enumerated()), id: \.offset) { index, on in
                if index > 0 {
                    WidgetWire(lit: lit[index - 1] && on).frame(width: 6)
                }
                WidgetLamp(tone: on ? .green : .off)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(dailies.spokenCount)
    }
}

struct WidgetWire: View {
    @Environment(\.widgetRenderingMode) private var mode
    let lit: Bool

    var body: some View {
        PublicSurface(shape: .rounded(1), paints: [.solid(lit ? PublicColor.lampGreenDim : PublicColor.unlit)])
            .opacity(mode == .fullColor || lit ? 1 : 0.25)
            .frame(height: 2)
    }
}

struct WidgetBulbList: View {
    let dailies: PublicWidgetFace.Dailies
    var spacing: CGFloat = 9

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(dailies.bulbs, id: \.name) { bulb in
                HStack(spacing: 7) {
                    WidgetLamp(tone: bulb.done ? .green : .off)
                    Text(bulb.name)
                        .publicText(WidgetType.bulb, color: bulb.done ? WidgetInk.bulbLit : PublicColor.muted)
                        .lineLimit(1)
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(dailies.spokenDetails)
    }
}

struct WidgetCellMeter: View {
    @Environment(\.widgetRenderingMode) private var mode
    let meter: CellMeterReading
    var cellHeight: CGFloat = 16

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<CellMeterReading.cells, id: \.self) { index in
                cell(lit: index < meter.lit)
                    .frame(height: cellHeight)
            }
        }
        .padding(5)
        .widgetWell(radius: 10, fullColor: mode == .fullColor)
        .accessibilityElement()
        .accessibilityLabel(meter.capped ? "Battery full, every cell red" : "\(meter.lit) of \(CellMeterReading.cells) cells lit")
    }

    @ViewBuilder private func cell(lit: Bool) -> some View {
        if mode != .fullColor {
            RoundedRectangle(cornerRadius: PublicRadius.placeholder)
                .fill(lit ? PublicColor.white : WidgetInk.lockTrack)
                .widgetAccentable(lit)
        } else if meter.capped {
            PublicSurface(shape: .rounded(3), paints: [.vertical([(0xFF6B5EFF, 0), (0xE8322AFF, 1)])],
                          shadows: [.outer(0, 0, 6, 0, 0xE8322A66)])
        } else if lit {
            PublicSurface(shape: .rounded(3), paints: [.vertical([(0x5CF27AFF, 0), (0x26A641FF, 1)])],
                          shadows: [.inset(0, 1, 0, 0, 0xFFFFFF59)])
        } else {
            PublicSurface(shape: .rounded(3), paints: [.solid(PublicColor.lampOff)])
        }
    }
}

struct WidgetSegments: View {
    @Environment(\.widgetRenderingMode) private var mode
    let lit: Int
    let total: Int

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<max(1, total), id: \.self) { index in
                if mode != .fullColor {
                    RoundedRectangle(cornerRadius: PublicRadius.indicator)
                        .fill(index < lit ? PublicColor.white : WidgetInk.lockTrack)
                        .widgetAccentable(index < lit)
                } else if index < lit {
                    PublicSurface(shape: .rounded(2), paints: [.vertical([(0x5CF27AFF, 0), (0x1FDC4AFF, 1)])],
                                  shadows: [.outer(0, 0, 6, 0, 0x39D35359)])
                } else {
                    PublicSurface(shape: .rounded(2), paints: [.solid(PublicColor.lampOff)])
                }
            }
        }
        .frame(height: 4)
    }
}

struct WidgetSilverBar: View {
    @Environment(\.widgetRenderingMode) private var mode
    let fraction: Double

    var body: some View {
        PublicSurface(shape: .rounded(2), paints: [.solid(PublicColor.artGround)], shadows: [.inset(0, 1, 2, 0, 0x000000BF)])
            .opacity(mode == .fullColor ? 1 : 0.1)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    PublicSurface(shape: .rounded(2), paints: [.horizontal([(0xF5F5F5FF, 0), (0xA1A1A1FF, 1)])])
                        .frame(width: proxy.size.width * min(max(fraction, 0), 1))
                }
            }
            .frame(height: 4)
    }
}

struct WidgetStars: View {
    @Environment(\.widgetRenderingMode) private var mode
    let earned: Int
    let total: Int
    var style = WidgetType.stars

    var body: some View {
        let unearned = mode == .fullColor ? PublicColor.machined : WidgetInk.lockTrack
        let groups = stride(from: 0, to: total, by: 3).map { start in
            (start..<min(total, start + 3)).reduce(Text("")) { line, index in
                Text("\(line)\(Text("★").foregroundStyle(index < earned ? PublicColor.text : unearned))")
            }
        }
        let line = groups.enumerated().reduce(Text("")) { line, group in
            group.offset == 0 ? group.element : Text("\(line) \(group.element)")
        }
        line.publicText(style, color: nil)
            .lineLimit(1)
            .fixedSize()
            .accessibilityLabel("\(earned) of \(total) stars")
    }
}

struct WidgetHairline: View {
    var vertical = true

    var body: some View {
        Rectangle().fill(WidgetInk.hairline)
            .frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }
}

struct WidgetSlab: ViewModifier {
    let padding: CGFloat

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .containerBackground(for: .widget) {
                PublicSurface(shape: .rounded(0), paints: [.vertical([(0x2C2E32FF, 0), (0x232528FF, 0.46), (0x1C1D20FF, 1)])],
                              shadows: [.inset(0, 1, 0, 0, 0xFFFFFF33), .inset(0, -2, 3, 0, 0x00000059)])
            }
    }
}

extension View {
    @ViewBuilder func widgetWell(radius: CGFloat, fullColor: Bool) -> some View {
        if fullColor {
            publicSurface(.well(radius: radius))
        } else {
            background(PublicColor.white.opacity(0.1), in: RoundedRectangle(cornerRadius: radius))
        }
    }

    func widgetSlab(_ size: PublicWidgetSize) -> some View {
        modifier(WidgetSlab(padding: size == .small ? 14 : 16))
    }
}

extension EnvironmentValues {
    /// Set only by the widget lab: the moment its fixtures stand at. Widgets and Live Activities count with system
    /// timers against the real clock; frozen, the same views print that moment's countdowns as text instead.
    @Entry var publicFrozenClock: Date?
}

enum WidgetClock {
    static func text(from start: Date, to end: Date, countsDown: Bool = true, frozen: Date?) -> Text {
        if let frozen {
            return Text(PublicWidgetFormat.ticker(countsDown ? end.timeIntervalSince(frozen) : frozen.timeIntervalSince(start)))
        }
        return Text(timerInterval: min(start, end)...end, countsDown: countsDown)
    }
}
