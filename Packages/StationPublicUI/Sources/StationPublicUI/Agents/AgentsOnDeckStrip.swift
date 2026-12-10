import StationCore
import StationDesignKit
import SwiftUI

/// 02.6: the On Deck slab collapsed into a 64 pt strip pinned under the head. `progress` runs 0 (slab, strip hidden)
/// to 1 (strip shown) straight from the scroll offset, with no curve and no settle (S6). A tap scrolls back to the
/// top, wired by the page.
struct AgentsOnDeckStrip: View {
    let deck: AgentsOnDeck
    var progress: CGFloat = 1
    let onTap: () -> Void

    var body: some View {
        let shown = Self.reveal(progress)
        Button(action: onTap) {
            HStack(spacing: 12) {
                thumb
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(PublicColor.up)
                            .frame(width: 6, height: 6)
                            .publicCastShadow(PublicColor.up.opacity(0.6), radius: 3, shape: .capsule)
                        TodayLCDText("ON DECK · \(deck.position)", size: 10, weight: .semibold, tracking: 0.12,
                                     ink: PublicColor.a1Green)
                            .frame(height: 12)
                    }
                    Text(deck.name)
                        .fixedPublicFont(.text(17, .bold))
                        .foregroundStyle(PublicColor.text)
                        .lineLimit(1)
                        .frame(height: 21)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                figures
            }
            .padding(.vertical, 7)
            .padding(.leading, 7)
            .padding(.trailing, 14)
            .frame(width: AgentsOnDeckLayout.width, height: AgentsOnDeckLayout.stripHeight)
            .background { PublicSlabBacking(cornerRadius: 22) }
            .contentShape(.rect(cornerRadius: 22))
        }
        .buttonStyle(.plain)
        .modifier(AgentsDeckFit(height: AgentsOnDeckLayout.stripHeight))
        .opacity(shown)
        .animation(nil, value: progress)
        .allowsHitTesting(shown >= 0.5)
        .accessibilityHidden(shown < 0.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("On deck, \(deck.name)")
        .accessibilityValue(AgentsOnDeckWords.value(deck))
        .accessibilityHint("Scrolls to the top")
    }

    /// The strip's opacity at a collapse progress: linear, clamped, never animated.
    static func reveal(_ progress: CGFloat) -> Double {
        progress.isFinite ? Double(min(max(progress, 0), 1)) : 0
    }

    private var figures: some View {
        let strip = deck.strip
        return VStack(alignment: .trailing, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(strip.lead)
                    .fixedPublicFont(.text(20, .black, expanded: true))
                    .foregroundStyle(PublicColor.text)
                    .frame(height: 22)
                if let delta = strip.delta {
                    Text(delta)
                        .fixedPublicFont(.text(13, .bold, tabular: true))
                        .foregroundStyle(strip.isDown ? PublicColor.down : PublicColor.up)
                        .frame(height: 16)
                }
            }
            Text(strip.line)
                .fixedPublicFont(.text(12, .semibold))
                .foregroundStyle(PublicColor.detail)
                .frame(height: 14)
        }
        .lineLimit(1)
        .fixedSize()
    }

    private var thumb: some View {
        ZStack {
            PublicColor.crtThumb
            if let framing = AgentArtFraming(deck.face, role: .avatar), deck.art != nil {
                PublicFramedImage(deck.art, framing: framing.cacheName) { framing.place(image: $0, frame: $1) } placeholder: {
                    EmptyView()
                }
            } else if deck.isBangboo {
                PublicRemoteImage(deck.art, fit: true)
                    .scaleEffect(1.5, anchor: UnitPoint(x: 0.5, y: 0.2))
            } else {
                PublicRemoteImage(deck.art, focus: .top)
            }
        }
        .clipShape(.rect(cornerRadius: 12))
        .overlay { Self.thumbGlass }
        .padding(3)
        .frame(width: 68, height: 50)
        .background { Self.thumbBezel }
    }

    /// The thumb's 12 pt vignette. The strip draws no scanlines.
    private static let thumbGlass = PublicSurface(shape: .rounded(12), paints: [],
                                                  shadows: [.inset(0, 0, 12, 0, 0x000000B3)])
    private static let thumbBezel = PublicSurface(
        shape: .rounded(15),
        paints: [.vertical([(0x2A2C30FF, 0), (0x17181BFF, 0.55), (0x0F1012FF, 1)])],
        shadows: [.inset(0, 0, 0, 1, 0x000000CC), .inset(0, 1, 0, 0, 0xFFFFFF1A), .outer(0, 0, 0, 1, 0x000000FF)]
    )
}

/// S6's one number, kept out of the page's state so a scroll frame redraws the strip and nothing else.
@Observable final class AgentsStripProgress {
    var value: CGFloat = 0

    /// Linear in the slab's bottom edge: 0 while it is a strip's height or more below the lip, 1 once it reaches the
    /// lip. `slab` is the anchor's frame in its scroll view, whose space starts below the strip's `band`, so the lip
    /// sits at `-band`. The anchor's top is the slab's top.
    nonisolated static func progress(slab: CGRect, band: CGFloat) -> CGFloat {
        let fit = AgentsOnDeckLayout.fit(slab.width)
        let strip = AgentsOnDeckLayout.stripHeight * fit
        let bottom = slab.minY + AgentsOnDeckLayout.slabHeight * fit
        return min(max((strip - band - bottom) / strip, 0), 1)
    }
}

/// 02.6: the strip in its band under the lip, on the ground so the deck scrolls out of sight behind it. Only the strip
/// takes touches; the band's margins let a drag through to the page.
struct AgentsStripBand: View {
    let deck: AgentsOnDeck
    let progress: AgentsStripProgress
    let onTap: () -> Void

    var body: some View {
        let progress = progress.value
        AgentsOnDeckStrip(deck: deck, progress: progress, onTap: onTap)
            .padding(.horizontal, PublicMetric.gutter)
            .padding(.top, AgentsOnDeckLayout.slabTop)
            .padding(.bottom, AgentsOnDeckLayout.stripBand - AgentsOnDeckLayout.slabTop - AgentsOnDeckLayout.stripHeight)
            .background {
                PublicColor.ground.opacity(AgentsOnDeckStrip.reveal(progress)).allowsHitTesting(false)
            }
    }
}
