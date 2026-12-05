import StationCore
import StationDesignKit
import SwiftUI

enum EndgameStyle {
    static let sectionTitle = PublicTextStyle(21, .bold, tracking: -0.01)
    static let sectionMeta = PublicTextStyle(13, tabular: true, color: PublicColor.detail)
    static let rowTitle = PublicTextStyle(16, .semibold)
    static let detail = PublicTextStyle(13, color: PublicColor.detail)
    static let detailFigure = PublicTextStyle(13, .semibold, tabular: true)
    static let muted = PublicTextStyle(12, tabular: true, color: PublicColor.muted)
    static let caption = PublicTextStyle(11, tabular: true, color: PublicColor.muted)
    static let kicker = PublicTextStyle(10.5, .bold, tracking: 0.12, color: PublicColor.detail, maxScale: 1.3)

    static let figure = PublicTextStyle(26, .bold, expanded: true, tracking: -0.02, tabular: true, maxScale: 1.3)
    static let bossFigure = PublicTextStyle(24, .bold, expanded: true, tracking: -0.02, tabular: true, maxScale: 1.3)
    static let sideFigure = PublicTextStyle(17, .bold, expanded: true, tabular: true, maxScale: 1.3)
    static let heroFigure = PublicTextStyle(34, .bold, expanded: true, tracking: -0.02, tabular: true, maxScale: 1.2)
    static let countdownFigure = PublicTextStyle(17, .bold, expanded: true, tabular: true, maxScale: 1.3)
    static let unit = PublicTextStyle(13, color: PublicColor.muted)
    static let delta = PublicTextStyle(15, .bold, tabular: true)
    static let smallDelta = PublicTextStyle(12, .bold, tabular: true)
    static let stat = PublicTextStyle(15, .bold, tabular: true)

    static let cellLabel = PublicTextStyle(11, tabular: true, color: PublicColor.muted, maxScale: 1.2)
    static let criticalLabel = PublicTextStyle(11, .semibold, color: PublicColor.figureDim, maxScale: 1.2)
    static let sideLabel = PublicTextStyle(13, .semibold, color: PublicColor.figureDim)
    static let plus = PublicTextStyle(13, .semibold, color: dim)
    static let tag = PublicTextStyle(11, .semibold, color: PublicColor.figureDim, maxScale: 1.3)
    static let teamNames = PublicTextStyle(12, color: PublicColor.figureDim)
    static let notAttempted = PublicTextStyle(15, .semibold, color: PublicColor.muted)
    static let barLabel = PublicTextStyle(9, .semibold, color: PublicColor.muted, maxScale: 1.2)
    static let legend = PublicTextStyle(12, color: PublicColor.figureDim)
    static let month = PublicTextStyle(10.5, .semibold, tracking: 0.06, color: PublicColor.muted, maxScale: 1.2)
    static let chartEnd = PublicTextStyle(12, .bold, tabular: true, maxScale: 1.2)
    static let keyLabel = PublicTextStyle(14, .bold)
    static let glyph = PublicTextStyle(30, .black, expanded: true, italic: true, maxScale: 1.2)
    static let gridDate = PublicTextStyle(8.5, .bold, tabular: true, color: faint, maxScale: 1.1)
    static let chevron = PublicTextStyle(13, .semibold, color: faint)
    static let faceInitials = PublicTextStyle(13, .heavy, expanded: true, italic: true, maxScale: 1)
    static let faceInitialsSmall = PublicTextStyle(10, .heavy, expanded: true, italic: true, maxScale: 1)
    static let bossInitials = PublicTextStyle(30, .black, expanded: true, italic: true, maxScale: 1)
    static let trackDay = PublicTextStyle(11, tabular: true, color: PublicColor.muted, maxScale: 1.2)
    static let chartKicker = PublicTextStyle(9.5, .bold, tracking: 0.1, color: PublicColor.muted, maxScale: 1.1)
    static let listDate = PublicTextStyle(13, .semibold, tabular: true)
    static let listName = PublicTextStyle(15, .semibold)
    static let listGlyph = PublicTextStyle(18, .black, expanded: true, italic: true, maxScale: 1.2)
    static let buffTitle = PublicTextStyle(15, .semibold)
    static let buffInitial = PublicTextStyle(14, .heavy, expanded: true, italic: true, color: PublicColor.muted, maxScale: 1)
    static let bestGlyph = PublicTextStyle(26, .black, expanded: true, italic: true, maxScale: 1.2)
    static let shareGlyph = PublicTextStyle(24, .black, expanded: true, italic: true, maxScale: 1)
    static let shareIcon = PublicTextStyle(15, .medium, color: PublicColor.muted)
    static let divider = PublicTextStyle(11, .semibold, tracking: 0.04, color: PublicColor.detail, maxScale: 1.3)
    static let toggle = PublicTextStyle(15)
    static let gridDay = PublicTextStyle(10, .bold, tabular: true, color: faint, maxScale: 1.1)

    static let dim = PublicColor.dimMetal
    static let openSilver = Color(hex: 0xB9BCC1)
    static let keyBottom = Color(hex: 0x1C1D20)
    static let shareStops: [Gradient.Stop] = [
        .init(color: Color(hex: 0x202226), location: 0),
        .init(color: Color(hex: 0x141517), location: 0.55),
        .init(color: Color(hex: 0x101113), location: 1),
    ]
    static let shareRadius: CGFloat = 28
    static let seasonSlotRadius: CGFloat = 3
    static let faint = Color(hex: 0x6A6E75)
    static let silver = PublicColor.figureDim
    static let silverDeep = Color(hex: 0x8A8D92)
    static let fresh = PublicColor.liveGreen
    static let shiyuLine = Color(hex: 0xC9CCD1)
    static let ratingS = Color(hex: 0xFF7A1A)
    static let ratingB = Color(hex: 0x6FB7FF)
    static let tagGround = Color(rgba: 0xFFFFFF0F)
    static let track = Color(rgba: 0xFFFFFF0D)
    static let rail = Color(rgba: 0xFFFFFF14)
}

struct EndgameSectionHeader<Trailing: View>: View {
    let title: String
    let trailing: Trailing

    init(_ title: String, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).publicText(EndgameStyle.sectionTitle).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 4)
    }
}

struct EndgameHairline: View {
    var leading: CGFloat = 0

    var body: some View {
        PublicColor.hairline.frame(height: 1).padding(.leading, leading)
    }
}
