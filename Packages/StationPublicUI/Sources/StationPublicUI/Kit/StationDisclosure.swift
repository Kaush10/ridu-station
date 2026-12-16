import StationDesignKit
import SwiftUI

struct StationDisclosure: View {
    let expanded: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @ScaledMetric(relativeTo: .body) private var width: CGFloat = 11

    var body: some View {
        let span = min(width, 15)
        Fold(depth: expanded ? -1 : 1)
            .stroke(style: StrokeStyle(lineWidth: span * 0.17, lineCap: .round, lineJoin: .round))
            .frame(width: span, height: span / 2)
            .frame(width: span + 3, height: span + 3)
            .animation(reduced ? nil : PublicMotion.tabSnap, value: expanded)
            .accessibilityHidden(true)
    }

    nonisolated private struct Fold: Shape {
        var depth: CGFloat

        var animatableData: CGFloat {
            get { depth }
            set { depth = newValue }
        }

        func path(in rect: CGRect) -> Path {
            let dy = rect.height / 2 * depth
            var path = Path()
            path.move(to: CGPoint(x: rect.minX, y: rect.midY - dy))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.midY + dy))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY - dy))
            return path
        }
    }
}
