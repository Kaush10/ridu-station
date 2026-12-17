import StationDesignKit
import SwiftUI

struct EventDeadlinePill: View {
    let text: String
    let isClosing: Bool

    var body: some View {
        let ink = isClosing ? PublicColor.passYellow : PublicColor.white
        HStack(spacing: 3) {
            EventDeadlineGlyph()
                .fill(ink)
                .frame(width: 10, height: 10)
                .accessibilityHidden(true)
            Text(text)
                .publicText(PublicTextStyle(10, .heavy, expanded: true, tabular: true, color: ink, maxScale: 1.1))
        }
        .fixedSize()
        .padding(.leading, 4)
        .padding(.trailing, 6)
        .padding(.vertical, 2.5)
        .background(PublicColor.black.opacity(0.85), in: .capsule)
    }
}

/// The deadline clock from the game's event list, redrawn as one shape: an outer ring, and inside it a solid middle
/// circle with a clean triangular pointer aimed at half past ten. The ring's hole winds against everything else, so a
/// single fill shades the whole mark.
nonisolated struct EventDeadlineGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let r = min(rect.width, rect.height) / 2
        let c = CGPoint(x: rect.midX, y: rect.midY)
        var path = Path()
        Self.circle(&path, center: c, radius: r, clockwise: false)
        Self.circle(&path, center: c, radius: r * 0.76, clockwise: true)
        Self.circle(&path, center: c, radius: r * 0.3, clockwise: false)
        // The pointer: a straight-sided triangle whose base corners sit on the middle circle, steep enough to meet it
        // at a corner rather than flow into it.
        let aim = Angle.degrees(-135)
        func point(_ angle: Angle, _ radius: CGFloat) -> CGPoint {
            CGPoint(x: c.x + cos(angle.radians) * radius, y: c.y + sin(angle.radians) * radius)
        }
        path.move(to: point(aim - .degrees(30), r * 0.3))
        path.addLine(to: point(aim, r * 0.64))
        path.addLine(to: point(aim + .degrees(30), r * 0.3))
        path.closeSubpath()
        return path
    }

    private static func circle(_ path: inout Path, center: CGPoint, radius: CGFloat, clockwise: Bool) {
        path.move(to: CGPoint(x: center.x + radius, y: center.y))
        path.addArc(center: center, radius: radius, startAngle: .zero, endAngle: .degrees(clockwise ? -360 : 360),
                    clockwise: clockwise)
        path.closeSubpath()
    }
}
