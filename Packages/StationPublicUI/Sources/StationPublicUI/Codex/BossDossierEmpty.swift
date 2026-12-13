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
        VStack(spacing: 16) {
            display
            VStack(spacing: 6) {
                Text(title).publicText(CodexSheetStyle.cardTitle).accessibilityAddTraits(.isHeader)
                Text(message).publicText(CodexSheetStyle.prose).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 8)
            .multilineTextAlignment(.center)
            MetalKey(actionTitle, action: action)
        }
        .padding(.bottom, 6)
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
        .frame(height: 94)
        .publicSurface(.instrumentWell())
        .crtGlass(radius: PublicRadius.instrument, depth: .strip)
        .accessibilityHidden(true)
    }
}
