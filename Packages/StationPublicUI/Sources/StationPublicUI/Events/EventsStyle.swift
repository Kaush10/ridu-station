import StationDesignKit
import SwiftUI

enum EventsStyle {
    static let filmBlack = Color(hex: 0x101214)
    static let filmGround = Color(hex: 0x141719)
    static let filmEdge = Color(hex: 0x272833)
    static let filmPink = Color(hex: 0xFC7BBE)
    static let filmBlue = Color(hex: 0x30D7F2)
    static let filmSide = Color(hex: 0x555966)
    static let filmSteel = Color(hex: 0xAFB5C0)
    static let filmSilver = Color(hex: 0xC7CAD4)
    static let filmShade = Color(hex: 0x858A96)
    static let filmHole = Color(hex: 0x202429)
    static let filmWindow = Color(hex: 0x22232A)
    static let filmStripes = [Color(hex: 0x31DDF4), Color(hex: 0xFF50A3), Color(hex: 0xFFD037)]

    static let sectionTitle = PublicTextStyle(21, .bold, tracking: -0.015)
    static let sectionCount = PublicTextStyle(13, color: PublicColor.muted)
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

    static let posterKicker = PublicTextStyle(11, .bold, tracking: 0.14, color: PublicColor.text, maxScale: 1.2)
    static let posterTitle = PublicTextStyle(21, .bold, tracking: -0.01, maxScale: 1.3)
    static let posterFigure = PublicTextStyle(28, .bold, expanded: true, tracking: -0.02, tabular: true, maxScale: 1.2)
    static let posterUnit = PublicTextStyle(13, color: PublicColor.muted, maxScale: 1.2)
    static let pillLabel = PublicTextStyle(12, .semibold, maxScale: 1.2)
    static let allClearTitle = PublicTextStyle(26, .bold, tracking: -0.01, maxScale: 1.25)
    static let allClearSubtitle = PublicTextStyle(14, color: PublicColor.detail, maxScale: 1.3)
    static let nextUpKicker = PublicTextStyle(11, .bold, tracking: 0.14, color: PublicColor.muted, maxScale: 1.2)
    static let bundleFigure = PublicTextStyle(30, .bold, expanded: true, tracking: -0.02, tabular: true, maxScale: 1.2)
    static let bundleUnit = PublicTextStyle(13, .medium, color: PublicColor.detail, maxScale: 1.2)
    static let railFigure = PublicTextStyle(18, .bold, expanded: true, tabular: true, maxScale: 1.2)
    static let boosterDrop = PublicTextStyle(26, .bold, expanded: true, tracking: -0.03, maxScale: 1.15)
    static let boosterTitle = PublicTextStyle(17, .semibold, maxScale: 1.3)
    static let boosterFigure = PublicTextStyle(24, .bold, expanded: true, tracking: -0.02, tabular: true, maxScale: 1.2)
    static let secondaryDrop = PublicTextStyle(15, .bold, expanded: true, tracking: -0.03, maxScale: 1.2)
    static let comingDate = PublicTextStyle(12, .bold, tracking: 0.08, color: PublicColor.detail, maxScale: 1.2)
    static let programmeKicker = PublicTextStyle(11, .bold, tracking: 0.14, color: PublicColor.detail, maxScale: 1.2)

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
    static let separator = Color(rgba: 0xFFFFFF0D)
    static let foldTint = Color(rgba: 0xFFFFFF05)
    static let scrimDark = Color(hex: 0x1C1D20)
    static let secondaryDropInk = Color(hex: 0x5A5D63)
    static let chargeCellLitBottom = Color(hex: 0xA1A4A9)
    static let chargeCellMidTop = Color(hex: 0x8A8D92)
    static let chargeCellMidBottom = Color(hex: 0x4A4D53)
    static let fold = PublicSurface(shape: .rounded(0), paints: [.solid(PublicColor.recess)],
                                    shadows: [.inset(0, 1, 0, 0, 0x0000008C), .inset(0, 2, 4, 0, 0x00000059)])

    static let dropSocket = PublicSurface.metalKey(shape: .rounded(12))
    static let linkRow = PublicSurface.metalKey(shape: .rounded(14))

    static let leadPosterSlab = PublicSurface.slab(shape: .continuous(26))

    static let railPosterCard = PublicSurface(
        shape: .continuous(22),
        paints: [.vertical([(0x2C2E32FF, 0), (0x232528FF, 0.46), (0x1C1D20FF, 1)])],
        shadows: [.inset(0, 1, 0, 0, 0xFFFFFF33), .inset(0, 0, 0, 1, 0xFFFFFF14), .outer(0, 0, 0, 1, 0x000000FF)]
    )

    static let railBannerCard = PublicSurface(
        shape: .continuous(20),
        paints: [.vertical([(0x2C2E32FF, 0), (0x232528FF, 0.46), (0x1C1D20FF, 1)])],
        shadows: [.inset(0, 1, 0, 0, 0xFFFFFF33), .inset(0, 0, 0, 1, 0xFFFFFF14), .outer(0, 0, 0, 1, 0x000000FF)]
    )

    static let rewardPill = PublicSurface(
        shape: .capsule,
        paints: [.vertical([(0x3A3D42FF, 0), (0x26282CFF, 0.55), (0x1D1F22FF, 1)])],
        shadows: [.inset(0, 1, 0, 0, 0xFFFFFF2E), .inset(0, 0, 0, 1, 0xFFFFFF1A), .outer(0, 0, 0, 1, 0x000000FF)]
    )

    static let boosterSocket = PublicSurface(
        shape: .rounded(16),
        paints: [.vertical([(0x3A3D42FF, 0), (0x26282CFF, 0.55), (0x1D1F22FF, 1)])],
        shadows: [.inset(0, 1, 0, 0, 0xFFFFFF2E), .inset(0, 0, 0, 1, 0xFFFFFF1A), .outer(0, 0, 0, 1, 0x000000FF),
                  .outer(0, 6, 12, 0, 0x0000008C)]
    )

    static let secondarySocket = PublicSurface(
        shape: .rounded(11),
        paints: [.vertical([(0x3A3D42FF, 0), (0x26282CFF, 0.55), (0x1D1F22FF, 1)])],
        shadows: [.inset(0, 1, 0, 0, 0xFFFFFF2E), .inset(0, 0, 0, 1, 0xFFFFFF1A), .outer(0, 0, 0, 1, 0x000000FF)]
    )

}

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
        .padding(.horizontal, 4)
    }
}

struct EventsHairline: View {
    var leading: CGFloat = 0
    var color: Color? = nil

    var body: some View {
        if let color {
            color.frame(height: 1).padding(.leading, leading)
        } else {
            StationHairline(leading: leading)
        }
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

struct EventsClaimedLamp: View {
    var body: some View {
        PublicSurface(shape: .rounded(5), paints: [.solid(PublicColor.lampGreen)],
                      shadows: [.inset(0, 1, 0, 0, 0xFFFFFF59), .inset(0, -7, 8, 0, 0x0000002E)])
            .equatable()
            .frame(width: 16, height: 16)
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

/// A trailing figure column that lines up with the words once the row stacks the figure under them.
private struct EventsFigureColumn: ViewModifier {
    let width: CGFloat
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        content.frame(minWidth: width, alignment: typeSize.publicStacks ? .leading : .trailing)
    }
}

extension View {
    func eventsFigureColumn(_ width: CGFloat) -> some View {
        modifier(EventsFigureColumn(width: width))
    }
}
