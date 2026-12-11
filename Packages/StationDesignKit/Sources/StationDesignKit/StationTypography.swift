import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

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
    /// A point on SF Pro's width axis, from 100 (standard) to 150, for a figure Paper sets between the named widths.
    /// Set, it wins over `expanded`.
    public let width: CGFloat?
    public let tabular: Bool
    public let italic: Bool

    public static func text(_ size: CGFloat, _ weight: Font.Weight = .regular, expanded: Bool = false,
                            width: CGFloat? = nil, tabular: Bool = false, italic: Bool = false) -> StationFontSpec {
        StationFontSpec(role: .text, size: size, weight: weight, expanded: expanded, width: width, tabular: tabular,
                        italic: italic)
    }

    public static func lcd(_ size: CGFloat, _ weight: Font.Weight = .regular) -> StationFontSpec {
        StationFontSpec(role: .lcd, size: size, weight: weight, expanded: false, width: nil, tabular: false, italic: false)
    }

    public static func symbol(_ size: CGFloat, _ weight: Font.Weight = .regular) -> StationFontSpec {
        StationFontSpec(role: .symbol, size: size, weight: weight, expanded: false, width: nil, tabular: false,
                        italic: false)
    }
}

nonisolated public struct SystemTypography: StationTypography {
    public init() {}

    public func font(_ spec: StationFontSpec) -> Font {
        var font = spec.role == .lcd
            ? Font.system(size: spec.size, weight: spec.weight, design: .monospaced)
            : Font.system(size: spec.size, weight: spec.weight)
        if spec.role == .text, let width = spec.width {
            font = Self.system(size: spec.size, weight: spec.weight, width: width)
        } else if spec.expanded {
            font = font.width(.expanded)
        }
        if spec.tabular { font = font.monospacedDigit() }
        if spec.italic { font = font.italic() }
        return font
    }
}

private extension SystemTypography {
    /// `Font.width` snaps to SF Pro's named widths, so a width between them goes to the variable axis directly.
    static func system(size: CGFloat, weight: Font.Weight, width: CGFloat) -> Font {
        let axis = [0x7764_7468 /* 'wdth' */: width]
        #if canImport(UIKit)
        let base = UIFont.systemFont(ofSize: size, weight: platformWeight(weight))
        let descriptor = base.fontDescriptor.addingAttributes([.init(rawValue: kCTFontVariationAttribute as String): axis])
        return Font(UIFont(descriptor: descriptor, size: size))
        #else
        let base = NSFont.systemFont(ofSize: size, weight: platformWeight(weight))
        let descriptor = base.fontDescriptor.addingAttributes([.init(rawValue: kCTFontVariationAttribute as String): axis])
        return Font(NSFont(descriptor: descriptor, size: size) ?? base)
        #endif
    }

    #if canImport(UIKit)
    typealias PlatformWeight = UIFont.Weight
    #else
    typealias PlatformWeight = NSFont.Weight
    #endif

    static func platformWeight(_ weight: Font.Weight) -> PlatformWeight {
        switch weight {
        case .ultraLight: .ultraLight
        case .thin: .thin
        case .light: .light
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        case .heavy: .heavy
        case .black: .black
        default: .regular
        }
    }
}

public extension EnvironmentValues {
    @Entry var stationTypography: any StationTypography = SystemTypography()
}

public extension StationTypography {
    nonisolated func font(_ style: PublicTextStyle, scale: CGFloat = 1) -> Font {
        font(.text(style.size * min(scale, style.maxScale), style.weight, expanded: style.expanded, width: style.width,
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
