import StationDesignKit
import SwiftUI

struct BossDossierEmpty: View {
    enum Kind { case cycle, runs }

    let kind: Kind
    let title: String
    let message: String
    let actionTitle: String
    let action: () -> Void

    var body: some View {
        DossierEmptyLayout {
            display
            VStack(spacing: 6) {
                Text(title).publicText(CodexSheetStyle.cardTitle).accessibilityAddTraits(.isHeader)
                Text(message).publicText(CodexSheetStyle.prose).lineSpacing(3)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8)
            .multilineTextAlignment(.center)
            MetalKey(actionTitle, action: action)
        }
    }

    private var display: some View {
        let ink = PublicColor.onAirPhosphor
        return ZStack {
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
            Group {
                switch kind {
                case .cycle:
                    Image(systemName: "calendar.badge.minus")
                        .fixedPublicFont(.symbol(42, .medium))
                case .runs:
                    HStack(spacing: 12) {
                        ForEach(0..<3, id: \.self) { index in
                            let size: CGFloat = index == 1 ? 40 : 26
                            EndgameStarShape()
                                .stroke(style: StrokeStyle(lineWidth: 2, lineJoin: .round))
                                .frame(width: size, height: size)
                                .opacity(index == 1 ? 1 : 0.55)
                        }
                    }
                }
            }
            .foregroundStyle(ink)
            .publicGlow(ink.opacity(0.4), radius: 8)
        }
        .publicSurface(.instrumentWell())
        .crtGlass(radius: PublicRadius.instrument, depth: .strip)
        .accessibilityHidden(true)
    }
}

/// The display keeps its share of the original card. The copy and action keep their intrinsic heights.
nonisolated struct DossierEmptyLayout: Layout {
    static let minimumDisplay: CGFloat = 94
    static let gap: CGFloat = 16
    static let foot: CGFloat = 6

    static func minimumHeight(content: CGFloat) -> CGFloat {
        minimumDisplay + 2 * gap + content + foot
    }

    static func displayHeight(content: CGFloat, available: CGFloat) -> CGFloat {
        minimumDisplay * max(1, available / minimumHeight(content: content))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let fit = ProposedViewSize(width: proposal.width, height: nil)
        let copy = subviews[1].sizeThatFits(fit)
        let action = subviews[2].sizeThatFits(fit)
        let minimum = Self.minimumHeight(content: copy.height + action.height)
        return CGSize(width: proposal.width ?? max(copy.width, action.width), height: max(proposal.height ?? 0, minimum))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let fit = ProposedViewSize(width: bounds.width, height: nil)
        let copy = subviews[1].sizeThatFits(fit).height
        let action = subviews[2].sizeThatFits(fit).height
        let display = Self.displayHeight(content: copy + action, available: bounds.height)
        let spare = max(0, bounds.height - Self.minimumHeight(content: copy + action) - (display - Self.minimumDisplay))
        let top = bounds.minY + spare * 0.15
        let gap = Self.gap + spare * 0.3
        subviews[0].place(at: CGPoint(x: bounds.midX, y: top), anchor: .top,
                          proposal: ProposedViewSize(width: bounds.width, height: display))
        subviews[1].place(at: CGPoint(x: bounds.midX, y: top + display + gap), anchor: .top, proposal: fit)
        subviews[2].place(at: CGPoint(x: bounds.midX, y: top + display + 2 * gap + copy), anchor: .top, proposal: fit)
    }
}
