import StationDesignKit
import SwiftUI

struct StationGlyphDisplay<Glyph: View>: View {
    @ViewBuilder let glyph: Glyph

    var body: some View {
        let ink = PublicColor.onAirPhosphor
        ZStack {
            Canvas { context, size in
                var dots = Path()
                for x in stride(from: CGFloat(0), through: size.width, by: 6) {
                    for y in stride(from: CGFloat(0), through: size.height, by: 6) {
                        dots.addEllipse(in: CGRect(x: x, y: y, width: 1.5, height: 1.5))
                    }
                }
                context.fill(dots, with: .color(ink.opacity(0.17)))
            }
            .padding(10)
            glyph
                .fixedPublicFont(.symbol(42, .medium))
                .foregroundStyle(ink)
        }
        .publicSurface(.instrumentWell())
        .crtGlass(radius: PublicRadius.instrument, depth: .strip)
        .accessibilityHidden(true)
    }
}

extension StationGlyphDisplay where Glyph == Image {
    init(systemName: String) {
        self.init { Image(systemName: systemName) }
    }
}

struct StationGlyphCard<Controls: View>: View {
    let systemName: String
    var minimumDisplay: CGFloat = 112
    let title: String
    let message: String
    @ViewBuilder let controls: Controls

    var body: some View {
        StationGlyphLayout(minimumDisplay: minimumDisplay, foot: 0) {
            StationGlyphDisplay(systemName: systemName)
            VStack(spacing: 6) {
                Text(title).publicText(PublicType.sectionHeader).accessibilityAddTraits(.isHeader)
                if !message.isEmpty {
                    Text(message).publicText(PublicTextStyle(15, color: PublicColor.detail)).lineSpacing(2)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8)
            .multilineTextAlignment(.center)
            VStack(spacing: 16) { controls }
        }
        .padding(PublicMetric.slabPadding)
        .background { PublicSlabBacking(cornerRadius: PublicRadius.slab) }
    }
}

/// The display keeps its share of the original card. The copy and action keep their intrinsic heights.
nonisolated struct StationGlyphLayout: Layout {
    var minimumDisplay: CGFloat = 94
    static let gap: CGFloat = 16
    var foot: CGFloat = 6

    func minimumHeight(content: CGFloat) -> CGFloat {
        minimumDisplay + 2 * Self.gap + content + foot
    }

    func displayHeight(content: CGFloat, available: CGFloat) -> CGFloat {
        minimumDisplay * max(1, available / minimumHeight(content: content))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let fit = ProposedViewSize(width: proposal.width, height: nil)
        let copy = subviews[1].sizeThatFits(fit)
        let action = subviews[2].sizeThatFits(fit)
        let minimum = minimumHeight(content: copy.height + action.height)
        return CGSize(width: proposal.width ?? max(copy.width, action.width), height: max(proposal.height ?? 0, minimum))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let fit = ProposedViewSize(width: bounds.width, height: nil)
        let copy = subviews[1].sizeThatFits(fit).height
        let action = subviews[2].sizeThatFits(fit).height
        let display = displayHeight(content: copy + action, available: bounds.height)
        let spare = max(0, bounds.height - minimumHeight(content: copy + action) - (display - minimumDisplay))
        let top = bounds.minY + spare * 0.15
        let gap = Self.gap + spare * 0.3
        subviews[0].place(at: CGPoint(x: bounds.midX, y: top), anchor: .top,
                          proposal: ProposedViewSize(width: bounds.width, height: display))
        subviews[1].place(at: CGPoint(x: bounds.midX, y: top + display + gap), anchor: .top, proposal: fit)
        subviews[2].place(at: CGPoint(x: bounds.midX, y: top + display + 2 * gap + copy), anchor: .top, proposal: fit)
    }
}
