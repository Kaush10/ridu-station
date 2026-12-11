import StationDesignKit
import SwiftUI

/// The slab a deck's front card sits on, Agents' on-deck CRT and the Codex cover alike, with its tucked tabs.
enum DeckSlab {
    static let radius: CGFloat = 28

    /// 05.1's selected tab: satin chrome lit to 70 % and easing to its shade, a rim on top and its wall below.
    static let satinTab = PublicSurface(
        shape: .corners(0, 0, tabFoot, tabFoot),
        paints: [.linear(angle: 180, stops: [.init(color: PublicColor.chromeSatinLit, location: 0),
                                             .init(color: PublicColor.chromeSatinLit, location: PublicChromeFinish.step),
                                             .init(color: PublicColor.chromeSatinShade, location: 1)])],
        // The rim and wall are chrome.satin's, chromeSatinRim and chromeSatinWall.
        shadows: [.inset(0, -1, 0, 0, 0xECEEF2FF), .outer(0, 2, 0, 0, 0x4B5364FF),
                  .outer(0, 8, 14, -8, 0x000000B3)])

    /// 05.1's other tabs: the dark battery face, ringed in black.
    static let darkTab = PublicSurface(
        shape: .corners(0, 0, tabFoot, tabFoot),
        paints: [.linear(angle: 180, stops: [.init(color: PublicColor.tabFaceTop, location: 0),
                                             .init(color: PublicColor.tabFaceMid, location: 0.6),
                                             .init(color: PublicColor.artGround, location: 1)])],
        shadows: [.inset(0, 1, 2, 0, 0x00000080), .inset(0, 0, 0, 1, 0xFFFFFF0A), .outer(0, 0, 0, 1, 0x000000FF),
                  .outer(0, 8, 14, -8, 0x000000B3)])

    static let tabFoot = PublicRadius.instrument
}

/// Polished chrome letters: a wall 2 pt under a face lit to 63 % and shaded below it.
struct DeckChromeLetters: View {
    let text: String
    let size: CGFloat
    var lineHeight: CGFloat = 34

    var body: some View {
        let letters = Text(text)
            .fixedPublicFont(.text(size, .black, expanded: true))
            .tracking(size * -0.02)
            .lineLimit(1)
            .fixedSize()
            .frame(height: lineHeight)
        letters
            .foregroundStyle(PublicColor.chromePolishedWall)
            .offset(y: 2)
            .overlay {
                letters.foregroundStyle(LinearGradient(stops: [.init(color: PublicColor.chromePolishedLit, location: 0),
                                                               .init(color: PublicColor.chromePolishedLit, location: 0.63),
                                                               .init(color: PublicColor.chromePolishedShade, location: 0.63),
                                                               .init(color: PublicColor.chromePolishedShade, location: 1)],
                                                       startPoint: .top, endPoint: .bottom))
            }
            .accessibilityHidden(true)
    }
}
