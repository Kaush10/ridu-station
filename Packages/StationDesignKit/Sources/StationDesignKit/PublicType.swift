import SwiftUI

nonisolated public struct PublicTextStyle: Hashable, Sendable {
    public var size: CGFloat
    public var weight: Font.Weight
    public var expanded: Bool
    /// A point on SF Pro's width axis (100 standard, 150 widest); set, it wins over `expanded`.
    public var width: CGFloat?
    /// Tracking in em.
    public var tracking: CGFloat
    public var tabular: Bool
    public var italic: Bool
    public var color: Color
    /// The largest Dynamic Type scale this style follows; figures stop early so a head keeps its shape.
    public var maxScale: CGFloat

    public init(_ size: CGFloat, _ weight: Font.Weight = .regular, expanded: Bool = false, width: CGFloat? = nil,
                tracking: CGFloat = 0, tabular: Bool = false, italic: Bool = false, color: Color = PublicColor.text,
                maxScale: CGFloat = 1.6) {
        self.size = size
        self.weight = weight
        self.expanded = expanded
        self.width = width
        self.tracking = tracking
        self.tabular = tabular
        self.italic = italic
        self.color = color
        self.maxScale = maxScale
    }

    public func colored(_ color: Color) -> PublicTextStyle {
        var copy = self
        copy.color = color
        return copy
    }
}

nonisolated public enum PublicType {
    public static let sectionHeader = PublicTextStyle(21, .bold)
    public static let rowTitle = PublicTextStyle(15, .semibold)
    public static let rowTitleLarge = PublicTextStyle(16, .semibold)
    public static let detail = PublicTextStyle(13, color: PublicColor.detail)
    public static let muted = PublicTextStyle(12, color: PublicColor.muted)
    public static let kicker = PublicTextStyle(11, .bold, tracking: 0.1, color: PublicColor.muted)
    public static let sheetTitle = PublicTextStyle(17, .semibold)
    public static let keyLabel = PublicTextStyle(15, .bold)
    public static let tileName = PublicTextStyle(13, .semibold)
    public static let bulbName = PublicTextStyle(12, .medium, color: PublicColor.detail)
    public static let legend = PublicTextStyle(12, color: PublicColor.detail)
    public static let month = PublicTextStyle(11, .bold, tracking: 0.1, color: PublicColor.muted, maxScale: 1.2)
    public static let weekday = PublicTextStyle(9, .semibold, color: PublicColor.faint, maxScale: 1.2)

    public static let figureHero = PublicTextStyle(44, .bold, expanded: true, tracking: -0.02, tabular: true, maxScale: 1.2)
    public static let figureLarge = PublicTextStyle(22, .bold, expanded: true, tracking: -0.02, tabular: true, maxScale: 1.3)
    public static let figureRow = PublicTextStyle(20, .bold, expanded: true, tabular: true, maxScale: 1.3)
    public static let figureCard = PublicTextStyle(18, .bold, expanded: true, tabular: true, maxScale: 1.3)
    public static let figureMeta = PublicTextStyle(12, .bold, expanded: true, tabular: true, color: PublicColor.figureDim, maxScale: 1.3)

    public static let unit = PublicTextStyle(13, color: PublicColor.muted)
    public static let unitLarge = PublicTextStyle(15, color: PublicColor.muted)
    public static let unitSmall = PublicTextStyle(12, color: PublicColor.muted)

    public static let deltaUp = PublicTextStyle(15, .bold, tabular: true, color: PublicColor.up)
    public static let deltaDown = PublicTextStyle(15, .bold, tabular: true, color: PublicColor.down)
    public static let grade = PublicTextStyle(15, .bold, expanded: true)
    public static let gradeWhisper = PublicTextStyle(11, .bold, tracking: 0.02, color: PublicColor.detail, maxScale: 1.3)

    public static let displayName = PublicTextStyle(40, .black, tracking: 0.02, color: PublicColor.white, maxScale: 1.1)
}

public struct PublicText: ViewModifier {
    let style: PublicTextStyle
    let color: Color?
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    @Environment(\.stationTypography) private var typography
    @Environment(\.stationSheetSurface) private var sheetSurface

    public func body(content: Content) -> some View {
        content
            .font(typography.font(style, scale: scale))
            .tracking(style.size * min(scale, style.maxScale) * style.tracking)
            .foregroundStyle(Self.resolvedInk(color ?? style.color, on: sheetSurface))
    }

    nonisolated public static func resolvedInk(_ color: Color, on surface: StationSheetSurface) -> Color {
        guard surface == .glass else { return color }
        if color == PublicColor.detail { return PublicColor.glassDetail }
        if color == PublicColor.muted { return PublicColor.glassMuted }
        if color == PublicColor.faint { return PublicColor.glassFaint }
        return color
    }
}

public extension View {
    func publicText(_ style: PublicTextStyle, color: Color? = nil) -> some View {
        modifier(PublicText(style: style, color: color))
    }

    /// Holds the line count at the default text size and below, and wraps the text in full above it.
    func publicLineLimit(_ lines: Int = 1) -> some View {
        modifier(PublicLineLimit(lines: lines))
    }
}

public extension DynamicTypeSize {
    /// Where side-by-side layouts stop fitting a phone and stack instead.
    var publicStacks: Bool { self >= .xxLarge }
}

private struct PublicLineLimit: ViewModifier {
    let lines: Int
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        content
            .lineLimit(typeSize > .large ? nil : lines)
            .fixedSize(horizontal: false, vertical: typeSize > .large)
    }
}

/// A figure and its unit on one baseline: "182 of 240", "7d", "68%". The digits change with a numeric transition. A figure
/// overflows its frame when it cannot fit.
public struct PublicFigure: View {
    private let value: String
    private let unit: String?
    private let style: PublicTextStyle
    private let unitStyle: PublicTextStyle
    private let color: Color?
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    @Environment(\.stationTypography) private var typography
    @Environment(\.stationSheetSurface) private var sheetSurface
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.publicFigureRoll) private var roll

    /// `color` recolours the digits and the unit together (an amber probability, an amber countdown).
    public init(_ value: String, unit: String? = nil, style: PublicTextStyle = PublicType.figureRow,
                unitStyle: PublicTextStyle = PublicType.unit, color: Color? = nil) {
        self.value = value
        self.unit = unit
        self.style = style
        self.unitStyle = unitStyle
        self.color = color
    }

    public var body: some View {
        let digits = Text(value)
            .font(typography.font(style, scale: scale))
            .tracking(style.size * min(scale, style.maxScale) * style.tracking)
            .foregroundStyle(PublicText.resolvedInk(color ?? style.color, on: sheetSurface))
        Group {
            if let unit {
                Text("\(digits)\(Text(unit).font(typography.font(unitStyle, scale: scale)).foregroundStyle(PublicText.resolvedInk(color ?? unitStyle.color, on: sheetSurface)))")
            } else {
                digits
            }
        }
        .lineLimit(1)
        .fixedSize()
        .contentTransition(reduceMotion ? .opacity : roll)
    }
}
