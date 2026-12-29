import CoreText
import SwiftUI
import Synchronization

/// SF Pro's variable axes for instrument figures between the named weights and widths.
nonisolated public struct StationFontAxes: Hashable, Sendable {
    public let width: CGFloat
    public let weight: CGFloat

    public init(width: CGFloat, weight: CGFloat) {
        self.width = width
        self.weight = weight
    }
}

/// Turns what a piece of text asks for into a font. The package ships `SystemTypography`; a host can set its own
/// through `\.stationTypography`, for example a licensed family the package must never bundle. Conform a
/// `nonisolated` type: the kit's canvases ask for fonts while they draw.
nonisolated public protocol StationTypography: Sendable {
    func font(_ spec: StationFontSpec) -> Font
}

nonisolated public struct StationFontSpec: Hashable, Sendable {
    nonisolated public enum Role: Hashable, Sendable {
        case text
        /// The phosphor LCD readout's monospaced face.
        case lcd
        /// An SF Symbol sized and weighted like text beside it.
        case symbol
    }

    public let role: Role
    /// Points, with Dynamic Type already applied.
    public let size: CGFloat
    public let weight: Font.Weight
    /// Uses the expanded width of the selected family.
    public let expanded: Bool
    public let axes: StationFontAxes?
    public let tabular: Bool
    public let italic: Bool

    public static func text(_ size: CGFloat, _ weight: Font.Weight = .regular, expanded: Bool = false,
                            axes: StationFontAxes? = nil, tabular: Bool = false, italic: Bool = false) -> StationFontSpec {
        StationFontSpec(role: .text, size: size, weight: weight, expanded: expanded, axes: axes, tabular: tabular,
                        italic: italic)
    }

    public static func lcd(_ size: CGFloat, _ weight: Font.Weight = .regular) -> StationFontSpec {
        StationFontSpec(role: .lcd, size: size, weight: weight, expanded: false, axes: nil, tabular: false, italic: false)
    }

    public static func symbol(_ size: CGFloat, _ weight: Font.Weight = .regular) -> StationFontSpec {
        StationFontSpec(role: .symbol, size: size, weight: weight, expanded: false, axes: nil, tabular: false,
                        italic: false)
    }
}

nonisolated public struct SystemTypography: StationTypography {
    private struct AxisKey: Hashable, Sendable {
        let size: CGFloat
        let width: CGFloat
        let weight: CGFloat
    }

    private struct CachedCTFont: @unchecked Sendable {
        let font: CTFont
    }

    private static let maxAxisCacheEntries = 64
    private static let axisFontCache = Mutex<[AxisKey: CachedCTFont]>([:])

    public init() {}

    public func font(_ spec: StationFontSpec) -> Font {
        var font: Font
        if let axes = spec.axes, let ctFont = Self.variableFont(size: spec.size, axes: axes) {
            font = Font(ctFont)
        } else {
            font = spec.role == .lcd
                ? Font.system(size: spec.size, weight: spec.weight, design: .monospaced)
                : Font.system(size: spec.size, weight: spec.weight)
            if spec.expanded {
                font = font.width(.expanded)
            }
        }
        if spec.tabular { font = font.monospacedDigit() }
        if spec.italic { font = font.italic() }
        return font
    }

    private static func variableFont(size: CGFloat, axes: StationFontAxes) -> CTFont? {
        guard size.isFinite, axes.width.isFinite, axes.weight.isFinite else { return nil }
        let key = AxisKey(size: size, width: axes.width, weight: axes.weight)
        if let cached = axisFontCache.withLock({ $0[key] }) {
            return cached.font
        }
        guard let base = CTFontCreateUIFontForLanguage(.system, size, nil) else { return nil }
        let variations = [0x7764_7468: axes.width, 0x7767_6874: axes.weight]
        let descriptor = CTFontDescriptorCreateCopyWithAttributes(
            CTFontCopyFontDescriptor(base), [kCTFontVariationAttribute: variations] as CFDictionary
        )
        let created = CTFontCreateWithFontDescriptor(descriptor, size, nil)
        axisFontCache.withLock { cache in
            if cache.count >= maxAxisCacheEntries {
                cache.removeAll(keepingCapacity: true)
            }
            cache[key] = CachedCTFont(font: created)
        }
        return created
    }
}

public extension EnvironmentValues {
    @Entry var stationTypography: any StationTypography = SystemTypography()
}

public extension StationTypography {
    nonisolated func font(_ style: PublicTextStyle, scale: CGFloat = 1) -> Font {
        font(.text(style.size * min(scale, style.maxScale), style.weight, expanded: style.expanded, axes: style.axes,
                   tabular: style.tabular, italic: style.italic))
    }
}

private struct PublicFont: ViewModifier {
    let spec: StationFontSpec
    @Environment(\.stationTypography) private var typography

    func body(content: Content) -> some View {
        content.font(typography.font(spec))
    }
}

public extension View {
    func fixedPublicFont(_ spec: StationFontSpec) -> some View {
        modifier(PublicFont(spec: spec))
    }
}

/// A line of LCD text whose ★ matches Paper's JetBrains Mono. SF Mono has no ★, and its fallback draws one at about
/// 60% of a digit's height (5.3 × 5.0 pt at 11 pt) where Paper's stands at digit height (8.5 × 8.0 pt, 05.1's well).
/// A larger font run would raise the line and widen it, so each ★ is drawn as a star in that box, sat on the baseline;
/// every other character is the line's own text.
public struct PublicLCDText: View {
    /// The board's ★ ink at 11 pt is 8.5 × 8.0, its foot 0.5 above the baseline, the next glyph's ink 3 after it. The
    /// drawn star's sharp tips lose about 0.6 × 1.1 of that to antialiasing, so its box is 9.2 × 9.1.
    nonisolated static let starWidth: CGFloat = 9.2 / 11
    nonisolated static let starHeight: CGFloat = 9.1 / 11
    nonisolated static let starLift: CGFloat = 0.25 / 11
    nonisolated static let starGap: CGFloat = 2.2 / 11

    private let text: String
    private let size: CGFloat
    private let weight: Font.Weight

    public init(_ text: String, size: CGFloat, weight: Font.Weight = .regular) {
        self.text = text
        self.size = size
        self.weight = weight
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            ForEach(Array(Self.runs(text).enumerated()), id: \.offset) { _, run in
                if run.isStar {
                    ForEach(0..<run.text.count, id: \.self) { _ in
                        PublicStar()
                            .fill(.foreground)
                            .frame(width: size * Self.starWidth, height: size * Self.starHeight)
                            .alignmentGuide(.firstTextBaseline) { $0[.bottom] + size * Self.starLift }
                            .padding(.trailing, size * Self.starGap)
                    }
                } else {
                    Text(verbatim: run.text)
                }
            }
        }
        .fixedPublicFont(.lcd(size, weight))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }

    static func runs(_ text: String) -> [(text: String, isStar: Bool)] {
        var runs: [(text: String, isStar: Bool)] = []
        for character in text {
            let isStar = character == "★"
            if let last = runs.last, last.isStar == isStar {
                runs[runs.count - 1].text.append(character)
            } else {
                runs.append((String(character), isStar))
            }
        }
        return runs
    }
}

/// A five-pointed star filling its frame, point up, as a typeface draws ★.
nonisolated public struct PublicStar: Shape {
    public init() {}

    public func path(in rect: CGRect) -> Path {
        let width = 2 * sin(Double.pi * 2 / 5)
        let height = 1 + cos(Double.pi / 5)
        var path = Path()
        for index in 0..<10 {
            let radius = index.isMultiple(of: 2) ? 1 : 0.381_966
            let angle = Double(index) * Double.pi / 5
            let point = CGPoint(x: (width / 2 + radius * sin(angle)) / width * rect.width + rect.minX,
                                y: (1 - radius * cos(angle)) / height * rect.height + rect.minY)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}
