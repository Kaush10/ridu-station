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
        StationGlyphLayout {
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

    @ViewBuilder
    private var display: some View {
        switch kind {
        case .cycle:
            StationGlyphDisplay(systemName: "calendar.badge.minus")
        case .runs:
            StationGlyphDisplay {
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
    }
}
