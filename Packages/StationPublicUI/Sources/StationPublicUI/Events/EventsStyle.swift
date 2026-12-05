import StationDesignKit
import SwiftUI

enum EventsStyle {
    static let sectionTitle = PublicTextStyle(21, .bold, tracking: -0.015)
    static let sectionCount = PublicTextStyle(15, color: PublicColor.muted)
    static let groupTitle = PublicTextStyle(17, .semibold, tracking: -0.01)
    static let groupCount = PublicTextStyle(13, color: PublicColor.muted)

    static let kicker = PublicTextStyle(10.5, .bold, tracking: 0.12, color: PublicColor.detail, maxScale: 1.3)
    static let versionTitle = PublicTextStyle(20, .semibold, tracking: -0.01)
    static let heroFigure = PublicTextStyle(44, .bold, expanded: true, tracking: -0.03, tabular: true, maxScale: 1.2)
    static let heroUnit = PublicTextStyle(17, color: PublicColor.muted, maxScale: 1.2)
    static let deadlineTitle = PublicTextStyle(16, .semibold)
    static let upNextFigure = PublicTextStyle(15, .bold, expanded: true, tabular: true, color: PublicColor.figureDim,
                                              maxScale: 1.3)
    static let upNextDetail = PublicTextStyle(13, color: PublicColor.muted)
    static let ruler = PublicTextStyle(11, tabular: true, color: PublicColor.muted, maxScale: 1.2)

    static let rowFigure = PublicTextStyle(17, .bold, expanded: true, tracking: -0.02, tabular: true, maxScale: 1.3)
    static let rowUnit = PublicTextStyle(12, color: PublicColor.muted, maxScale: 1.3)
    static let dropKey = PublicTextStyle(16, .bold, expanded: true, tracking: -0.02, maxScale: 1.2)
    static let code = PublicTextStyle(16, .bold, tracking: 0.06, tabular: true)
    static let codeSettled = PublicTextStyle(15, .bold, tracking: 0.06, tabular: true, color: PublicColor.figureDim)
    static let note = PublicTextStyle(12, color: PublicColor.muted)
    static let footnote = PublicTextStyle(12, color: faint)
    static let date = PublicTextStyle(10.5, .bold, tracking: 0.12, maxScale: 1.3)
    static let weekday = PublicTextStyle(12, color: PublicColor.muted)
    static let comingFigure = PublicTextStyle(15, .bold, expanded: true, tabular: true, maxScale: 1.3)
    static let comingDrop = PublicTextStyle(17, .bold, expanded: true, tabular: true, color: PublicColor.figureDim,
                                            maxScale: 1.3)

    static let calmTitle = PublicTextStyle(16, .semibold)
    static let sheetTitle = PublicTextStyle(26, .bold, tracking: -0.02)
    static let timeLeft = PublicTextStyle(34, .bold, expanded: true, tracking: -0.02, tabular: true, maxScale: 1.2)
    static let timeLeftUnit = PublicTextStyle(15, color: PublicColor.muted, maxScale: 1.2)
    static let rewardName = PublicTextStyle(14, .semibold)
    static let summary = PublicTextStyle(15, color: PublicColor.detail)
    static let bigKey = PublicTextStyle(17, .bold)
    static let sheetKey = PublicTextStyle(16, .bold)

    static let faint = Color(hex: 0x6A6E75)
    static let claimSeam = Color(hex: 0x0D0E10)
    static let activeDrop = Color(hex: 0x6CF58A)
    static let hairline = Color(rgba: 0xFFFFFF0A)

    static let fold = PublicSurface(shape: .rounded(0), paints: [.solid(PublicColor.recess)],
                                    shadows: [.inset(0, 1, 0, 0, 0x0000008C), .inset(0, 2, 4, 0, 0x00000059)])

    /// Paper `1LBP-1`.
    static let heldKey = PublicSurface(shape: .capsule,
                                       paints: [.vertical([(0xCDD0D4FF, 0), (0xDDE0E3FF, 0.6), (0xE6E8EBFF, 1)])],
                                       shadows: [.inset(0, 2, 4, 0, 0x00000047), .inset(0, 0, 0, 1, 0x0000001A),
                                                 .outer(0, 0, 0, 1, 0x000000FF), .outer(0, 1, 2, 0, 0x00000080)])

    /// Paper `1DYX-1`.
    static let dropSocket = PublicSurface.metalKey(shape: .rounded(12))

    /// Paper `1LW3-1`.
    static let linkRow = PublicSurface.metalKey(shape: .rounded(14))
}

/// Paper `1D8L-1`.
struct EventsSectionHeader: View {
    let title: String
    var count: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).publicText(EventsStyle.sectionTitle).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let count {
                Text(count).publicText(EventsStyle.sectionCount).contentTransition(.numericText())
            }
        }
    }
}

struct EventsHairline: View {
    var leading: CGFloat = 0
    var color: Color = PublicColor.hairline

    var body: some View {
        color.frame(height: 1).padding(.leading, leading)
    }
}

struct EventsLamp: View {
    var lit = true

    var body: some View {
        Circle()
            .fill(lit ? AnyShapeStyle(PublicColor.up)
                      : AnyShapeStyle(LinearGradient(colors: [PublicColor.bezel, PublicColor.machined, PublicColor.inactiveMetal],
                                                     startPoint: .top, endPoint: .bottom)))
            .overlay { if !lit { Circle().strokeBorder(EventsStyle.claimSeam, lineWidth: 1) } }
            .frame(width: 6, height: 6)
            .background { if lit { Circle().fill(Color(rgba: 0x39D3538C)).frame(width: 6, height: 6).blur(radius: 3) } }
            .accessibilityHidden(true)
    }
}

struct EventsRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .background(PublicColor.white.opacity(configuration.isPressed ? 0.04 : 0))
            .animation(PublicMotion.press, value: configuration.isPressed)
    }
}

struct EventsKeyStyle: ButtonStyle {
    var kind: PublicKeyKind = .lit
    var height: CGFloat = 50
    var label: PublicTextStyle = EventsStyle.sheetKey
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .publicText(label, color: kind == .lit ? PublicColor.onLit : PublicColor.text)
            .lineLimit(1)
            .padding(.horizontal, 22)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background {
                switch kind {
                case .metal: PublicSurface.metalKey().equatable()
                case .lit: PublicSurface.litKey().equatable()
                }
            }
            .contentShape(Capsule())
            .publicPressed(configuration.isPressed)
            .opacity(isEnabled ? 1 : 0.5)
            .sensoryFeedback(kind == .lit ? PublicHaptics.litKey : PublicHaptics.metalKey, trigger: configuration.isPressed) { _, down in
                down
            }
    }
}
