import SwiftUI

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
    public let tabular: Bool
    public let italic: Bool

    public static func text(_ size: CGFloat, _ weight: Font.Weight = .regular, expanded: Bool = false,
                            tabular: Bool = false, italic: Bool = false) -> StationFontSpec {
        StationFontSpec(role: .text, size: size, weight: weight, expanded: expanded, tabular: tabular, italic: italic)
    }

    public static func lcd(_ size: CGFloat, _ weight: Font.Weight = .regular) -> StationFontSpec {
        StationFontSpec(role: .lcd, size: size, weight: weight, expanded: false, tabular: false, italic: false)
    }

    public static func symbol(_ size: CGFloat, _ weight: Font.Weight = .regular) -> StationFontSpec {
        StationFontSpec(role: .symbol, size: size, weight: weight, expanded: false, tabular: false, italic: false)
    }
}

nonisolated public struct SystemTypography: StationTypography {
    public init() {}

    public func font(_ spec: StationFontSpec) -> Font {
        var font = spec.role == .lcd
            ? Font.system(size: spec.size, weight: spec.weight, design: .monospaced)
            : Font.system(size: spec.size, weight: spec.weight)
        if spec.expanded { font = font.width(.expanded) }
        if spec.tabular { font = font.monospacedDigit() }
        if spec.italic { font = font.italic() }
        return font
    }
}

public extension EnvironmentValues {
    @Entry var stationTypography: any StationTypography = SystemTypography()
}

public extension StationTypography {
    nonisolated func font(_ style: PublicTextStyle, scale: CGFloat = 1) -> Font {
        font(.text(style.size * min(scale, style.maxScale), style.weight, expanded: style.expanded,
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
