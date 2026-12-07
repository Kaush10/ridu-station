import StationDesignKit
import SwiftUI

enum EventsStyle {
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

    static let ceremonyTallySealed = PublicTextStyle(52, .bold, expanded: true, tracking: -0.03, tabular: true, maxScale: 1.15)
    static let ceremonyTallyLive = PublicTextStyle(40, .bold, expanded: true, tracking: -0.03, tabular: true, maxScale: 1.15)
    static let ceremonyTallyAfterglow = PublicTextStyle(76, .bold, expanded: true, tracking: -0.04, tabular: true, maxScale: 1.1)
    static let ceremonyTallyOf = PublicTextStyle(15, .medium, color: PublicColor.muted, maxScale: 1.2)
    static let ceremonyPulls = PublicTextStyle(20, .semibold, tabular: true, maxScale: 1.2)
    static let ceremonyPullsUnit = PublicTextStyle(13, color: PublicColor.muted, maxScale: 1.2)
    static let ceremonyStatusTitle = PublicTextStyle(17, .semibold, maxScale: 1.3)
    static let ceremonyTicketIndex = PublicTextStyle(10, .bold, tracking: 0.14, maxScale: 1.15)
    static let ceremonyTicketCode = PublicTextStyle(26, .semibold, tracking: 0.01, maxScale: 1.1)
    static let ceremonyTicketMiniCode = PublicTextStyle(9, .bold, expanded: true, tracking: 0.04, maxScale: 1.0)
    static let ceremonyTicketPeekCode = PublicTextStyle(22, .semibold, expanded: true, tracking: 0.02, maxScale: 1.0)
    static let ceremonyTicketReward = PublicTextStyle(13, .semibold, maxScale: 1.15)
    static let ceremonyTicketStubCount = PublicTextStyle(17, .bold, expanded: true, tabular: true, maxScale: 1.1)
    static let ceremonyStampMain = PublicTextStyle(18, .heavy, expanded: true, tracking: 0.02, maxScale: 1.0)
    static let ceremonyStampSub = PublicTextStyle(8, .bold, tracking: 0.16, maxScale: 1.0)
    static let ceremonyUsedMain = PublicTextStyle(16, .heavy, expanded: true, tracking: 0.06, maxScale: 1.0)
    static let ceremonyBonusName = PublicTextStyle(15, .medium, color: PublicColor.figureDim, maxScale: 1.25)
    static let ceremonyBonusCount = PublicTextStyle(15, .semibold, expanded: true, tabular: true, maxScale: 1.25)
    static let envelopeCaption = PublicTextStyle(11, .bold, tracking: 0.16, color: PublicColor.muted, maxScale: 1.15)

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
    static let separator = Color(rgba: 0xFFFFFF0D)
    static let foldTint = Color(rgba: 0xFFFFFF05)
    static let scrimDark = Color(hex: 0x1C1D20)
    static let secondaryDropInk = Color(hex: 0x5A5D63)
    static let chargeCellLitBottom = Color(hex: 0xA1A4A9)
    static let chargeCellMidTop = Color(hex: 0x8A8D92)
    static let chargeCellMidBottom = Color(hex: 0x4A4D53)
    static let ticketInk = Color(hex: 0x0B0B0B)
    static let ticketMuted = Color(hex: 0x8A8D92)
    static let ticketReward = Color(hex: 0x3A3D42)
    static let ticketDash = Color(hex: 0xB9BCC1)
    static let ticketNotch = Color(hex: 0x25272A)
    static let ticketUsedCode = Color(hex: 0xD0D2D6)
    static let ticketUsedReward = Color(hex: 0x6A6E75)
    static let ticketUsedStamp = Color(rgba: 0xC9CCD1D9)
    static let stampGreen = Color(rgba: 0x12A338E6)
    static let stampGreenInner = Color(rgba: 0x12A338B3)
    static let bulbArming = Color(hex: 0xC9CCD1)
    static let bulbSkipped = Color(hex: 0x6A6E75)
    static let bulbSkippedLink = Color(hex: 0x4A4D53)
    static let lcdCellFull = Color(hex: 0x5CF27A)
    static let lcdCellHalf = Color(hex: 0x2E7A40)
    static let lcdCellEmpty = Color(hex: 0x142016)
    static let lcdCellGlow = Color(rgba: 0x50FF7866)
    static let lcdNumeralGlow = Color(rgba: 0x50FF7899)
    static let envelopeFlapFill = Color(rgba: 0xFFFFFF0D)
    static let envelopeFlapStroke = Color(rgba: 0x00000073)
    static let envelopeFlapHighlight = Color(rgba: 0xFFFFFF1F)
    static let envelopeCrease = Color(rgba: 0x00000059)

    static let fold = PublicSurface(shape: .rounded(0), paints: [.solid(PublicColor.recess)],
                                    shadows: [.inset(0, 1, 0, 0, 0x0000008C), .inset(0, 2, 4, 0, 0x00000059)])

    static let heldKey = PublicSurface(shape: .capsule,
                                       paints: [.vertical([(0xCDD0D4FF, 0), (0xDDE0E3FF, 0.6), (0xE6E8EBFF, 1)])],
                                       shadows: [.inset(0, 2, 4, 0, 0x00000047), .inset(0, 0, 0, 1, 0x0000001A),
                                                 .outer(0, 0, 0, 1, 0x000000FF), .outer(0, 1, 2, 0, 0x00000080)])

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

    static let ticketLit = PublicSurface(
        shape: .rounded(16),
        paints: [.vertical([(0xFFFFFFFF, 0), (0xF1F2F4FF, 0.6), (0xDCDFE3FF, 1)])],
        shadows: [.inset(0, 1, 0, 0, 0xFFFFFFFF), .inset(0, -2, 0, 0, 0x00000014), .outer(0, 0, 0, 1, 0x000000FF),
                  .outer(0, 22, 34, -12, 0x000000F2), .outer(0, 0, 40, 0, 0xFFFFFF14)]
    )

    static let ticketWarming = PublicSurface(
        shape: .rounded(16),
        paints: [.vertical([(0xF4F5F6FF, 0), (0xE4E6E9FF, 0.6), (0xCBCED3FF, 1)])],
        shadows: [.inset(0, 1, 0, 0, 0xFFFFFFFF), .inset(0, -2, 0, 0, 0x00000014), .outer(0, 0, 0, 1, 0x000000FF),
                  .outer(0, 26, 36, -12, 0x000000F2)]
    )

    static let ticketWaiting = PublicSurface(
        shape: .rounded(16),
        paints: [.vertical([(0xD9DBDEFF, 0), (0xC4C7CBFF, 0.6), (0xA9ACB1FF, 1)])],
        shadows: [.inset(0, 1, 0, 0, 0xFFFFFFCC), .outer(0, 0, 0, 1, 0x000000FF), .outer(0, 14, 24, -10, 0x000000E6)]
    )

    static let ticketUsed = PublicSurface(
        shape: .rounded(16),
        paints: [.vertical([(0x5A5D63FF, 0), (0x484B51FF, 0.6), (0x3A3D42FF, 1)])],
        shadows: [.inset(0, 1, 0, 0, 0xFFFFFF33), .inset(0, -2, 0, 0, 0x00000033), .outer(0, 0, 0, 1, 0x000000FF),
                  .outer(0, 18, 30, -12, 0x000000E6)]
    )

    static let envelopeBody = PublicSurface(
        shape: .rounded(20),
        paints: [.vertical([(0x4A4D53FF, 0), (0x36393EFF, 0.45), (0x28292DFF, 1)])],
        shadows: [.inset(0, 1, 0, 0, 0xFFFFFF40), .inset(0, 0, 0, 1, 0xFFFFFF14), .inset(0, -2, 3, 0, 0x00000059),
                  .outer(0, 0, 0, 1, 0x000000FF), .outer(0, 22, 36, -14, 0x000000E6)]
    )

    static let miniEnvelopeBody = PublicSurface(
        shape: .rounded(12),
        paints: [.vertical([(0x46494FFF, 0), (0x34373CFF, 0.5), (0x2A2C30FF, 1)])],
        shadows: [.inset(0, 1, 0, 0, 0xFFFFFF38), .inset(0, 0, 0, 1, 0xFFFFFF14), .outer(0, 0, 0, 1, 0x000000FF),
                  .outer(0, 10, 18, -8, 0x000000CC)]
    )

    static let sealMedallion = PublicSurface(
        shape: .capsule,
        paints: [.vertical([(0xFFFFFFFF, 0), (0xECEEF0FF, 0.55), (0xD4D7DBFF, 1)])],
        shadows: [.inset(0, 1, 0, 0, 0xFFFFFFFF), .inset(0, -3, 0, 0, 0x00000024), .outer(0, 0, 0, 1, 0x000000FF),
                  .outer(0, 0, 24, 0, 0xFFFFFF38), .outer(0, 6, 14, 0, 0x000000B3)]
    )

    static let miniSealMedallion = PublicSurface(
        shape: .capsule,
        paints: [.vertical([(0xFFFFFFFF, 0), (0xECEEF0FF, 0.55), (0xD4D7DBFF, 1)])],
        shadows: [.inset(0, 1, 0, 0, 0xFFFFFFFF), .inset(0, -2, 0, 0, 0x00000024), .outer(0, 0, 0, 1, 0x000000FF),
                  .outer(0, 0, 14, 0, 0xFFFFFF33), .outer(0, 4, 8, 0, 0x00000099)]
    )

    static let peekTicket = PublicSurface(
        shape: .rounded(14),
        paints: [.vertical([(0xFFFFFFFF, 0), (0xECEEF0FF, 0.6), (0xD4D7DBFF, 1)])],
        shadows: [.inset(0, 1, 0, 0, 0xFFFFFFFF), .outer(0, 0, 0, 1, 0x000000FF), .outer(0, 10, 18, -8, 0x000000CC)]
    )

    static let miniPeekTicket = PublicSurface(
        shape: .rounded(9),
        paints: [.vertical([(0xFFFFFFFF, 0), (0xECEEF0FF, 0.6), (0xD4D7DBFF, 1)])],
        shadows: [.inset(0, 1, 0, 0, 0xFFFFFFFF), .outer(0, 0, 0, 1, 0x000000FF), .outer(0, 6, 10, -4, 0x000000B3)]
    )

    static let cooldownBay = PublicSurface(
        shape: .rounded(16),
        paints: [.solid(PublicColor.lcdGlass)],
        shadows: [.inset(0, 2, 3, 0, 0x000000E6), .inset(0, 0, 0, 1, 0xFFFFFF0D), .outer(0, 1, 0, 0, 0xFFFFFF12)]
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

struct EventsStatusLampSquare: View {
    enum State: Hashable {
        case done, armed, off
    }

    let state: State
    var size: CGFloat = 14

    var body: some View {
        let radius: CGFloat = size >= 16 ? 5 : 4.5
        let surface: PublicSurface = switch state {
        case .done:
            PublicSurface(shape: .rounded(radius), paints: [.solid(PublicColor.lampGreen)],
                          shadows: [.inset(0, 1, 0, 0, 0xFFFFFF59), .inset(0, -7, 8, 0, 0x0000002E)])
        case .armed:
            PublicSurface(shape: .rounded(radius), paints: [.solid(PublicColor.text)],
                          shadows: [.inset(0, 1, 0, 0, 0xFFFFFFFF), .inset(0, -7, 8, 0, 0x0000002E),
                                    .outer(0, 0, 8, 0, 0xFFFFFF59)])
        case .off:
            PublicSurface(shape: .rounded(radius), paints: [.solid(PublicColor.lampOff)],
                          shadows: [.inset(0, 1, 0, 0, 0xFFFFFF1A), .inset(0, -7, 8, 0, 0x0000002E)])
        }
        surface.equatable()
            .frame(width: size, height: size)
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

struct EventsKeyStyle: ButtonStyle {
    var kind: PublicKeyKind = .lit
    var height: CGFloat = 50
    var label: PublicTextStyle = EventsStyle.sheetKey
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.stationSheetSurface) private var sheetSurface

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .publicText(label, color: kind == .lit ? PublicColor.onLit : PublicColor.text)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 22)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background {
                switch kind {
                case .metal: PublicSurface.metalKey().resolved(for: sheetSurface).equatable()
                case .lit: PublicSurface.litKey().equatable()
                }
            }
            .contentShape([.interaction, .accessibility], height < PublicMetric.tap
                ? AnyShape(PublicHitArea(vertical: (PublicMetric.tap - height) / 2))
                : AnyShape(Capsule()))
            .publicPressed(configuration.isPressed)
            .opacity(isEnabled ? 1 : 0.5)
            .sensoryFeedback(kind == .lit ? PublicHaptics.litKey : PublicHaptics.metalKey, trigger: configuration.isPressed) { _, down in
                down
            }
    }
}
