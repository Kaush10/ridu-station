import StationDesignKit
import SwiftUI

nonisolated struct EventsGlyph: Shape {
    let box: CGSize
    let draw: @Sendable (inout Path) -> Void

    func path(in rect: CGRect) -> Path {
        var path = Path()
        draw(&path)
        return path.applying(CGAffineTransform(translationX: rect.minX, y: rect.minY)
            .scaledBy(x: rect.width / box.width, y: rect.height / box.height))
    }

    static let caret = EventsGlyph(box: CGSize(width: 12, height: 8)) { path in
        path.move(to: CGPoint(x: 1.5, y: 1.5))
        path.addLine(to: CGPoint(x: 6, y: 6))
        path.addLine(to: CGPoint(x: 10.5, y: 1.5))
    }

    static let chevron = EventsGlyph(box: CGSize(width: 8, height: 12)) { path in
        path.move(to: CGPoint(x: 1.5, y: 1.5))
        path.addLine(to: CGPoint(x: 6, y: 6))
        path.addLine(to: CGPoint(x: 1.5, y: 10.5))
    }

    static let check = EventsGlyph(box: CGSize(width: 12, height: 10)) { path in
        path.move(to: CGPoint(x: 1.5, y: 5.2))
        path.addLine(to: CGPoint(x: 4.5, y: 8))
        path.addLine(to: CGPoint(x: 10.5, y: 1.8))
    }

    static let historyCheck = EventsGlyph(box: CGSize(width: 14, height: 14)) { path in
        path.move(to: CGPoint(x: 3, y: 7.4))
        path.addLine(to: CGPoint(x: 5.6, y: 10))
        path.addLine(to: CGPoint(x: 11, y: 4.4))
    }

    static let claimCheck = EventsGlyph(box: CGSize(width: 20, height: 20)) { path in
        path.move(to: CGPoint(x: 4.5, y: 10.5))
        path.addLine(to: CGPoint(x: 8.1, y: 14.1))
        path.addLine(to: CGPoint(x: 15.5, y: 6.5))
    }

    static let key = EventsGlyph(box: CGSize(width: 18, height: 18)) { path in
        path.addEllipse(in: CGRect(x: 5.5 - 3.6, y: 9 - 3.6, width: 7.2, height: 7.2))
        path.move(to: CGPoint(x: 9.1, y: 9))
        path.addLine(to: CGPoint(x: 16.5, y: 9))
        path.move(to: CGPoint(x: 14, y: 9))
        path.addLine(to: CGPoint(x: 14, y: 11.8))
        path.move(to: CGPoint(x: 16.5, y: 9))
        path.addLine(to: CGPoint(x: 16.5, y: 11.2))
    }

    static let copy = EventsGlyph(box: CGSize(width: 16, height: 16)) { path in
        path.addRoundedRect(in: CGRect(x: 4.5, y: 4.5, width: 8, height: 8), cornerSize: CGSize(width: 2, height: 2))
        path.move(to: CGPoint(x: 9.5, y: 2.5))
        path.addLine(to: CGPoint(x: 3.5, y: 2.5))
        path.addArc(svgTo: CGPoint(x: 2, y: 4), radius: 1.5, sweep: false)
        path.addLine(to: CGPoint(x: 2, y: 10))
    }

    static let link = EventsGlyph(box: CGSize(width: 18, height: 18)) { path in
        path.move(to: CGPoint(x: 7.5, y: 10.5))
        path.addLine(to: CGPoint(x: 10.5, y: 7.5))
        path.move(to: CGPoint(x: 8, y: 5.5))
        path.addLine(to: CGPoint(x: 9.2, y: 4.3))
        path.addArc(svgTo: CGPoint(x: 13.5, y: 8.6), radius: 3, sweep: true)
        path.addLine(to: CGPoint(x: 12.3, y: 9.8))
        path.move(to: CGPoint(x: 10, y: 12.5))
        path.addLine(to: CGPoint(x: 8.8, y: 13.7))
        path.addArc(svgTo: CGPoint(x: 4.5, y: 9.4), radius: 3, sweep: true)
        path.addLine(to: CGPoint(x: 5.7, y: 8.2))
    }
}

nonisolated extension Path {
    /// SVG's small arc `a r r 0 0 sweep` from the current point to `end`; `sweep` turns the way angles grow on screen.
    mutating func addArc(svgTo end: CGPoint, radius: CGFloat, sweep: Bool) {
        guard let start = currentPoint else { return }
        let dx = end.x - start.x, dy = end.y - start.y
        let chord = (dx * dx + dy * dy).squareRoot()
        guard chord > 0 else { return }
        let rise = max(0, radius * radius - chord * chord / 4).squareRoot()
        let mid = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
        let normal = CGPoint(x: -dy / chord, y: dx / chord)
        let side: CGFloat = sweep ? 1 : -1
        let center = CGPoint(x: mid.x + normal.x * rise * side, y: mid.y + normal.y * rise * side)
        let from = Angle(radians: atan2(start.y - center.y, start.x - center.x))
        let to = Angle(radians: atan2(end.y - center.y, end.x - center.x))
        addArc(center: center, radius: radius, startAngle: from, endAngle: to, clockwise: !sweep)
    }
}

struct EventsCheckDot: View {
    var size: CGFloat = 20
    var used = false

    var body: some View {
        Circle()
            .fill(used ? PublicColor.machined : PublicColor.up)
            .overlay {
                EventsGlyph.check
                    .stroke(used ? PublicColor.detail : PublicColor.onLit, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .frame(width: size * 0.5, height: size * 10 / 24)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// The waiting ring on a held key: a faint circle and a quarter turning once every 0.8 s (18 pt). Driven by the
/// frame clock, so the turn never leaks into the layout around it.
struct EventsSpinner: View {
    var color: Color = PublicColor.onLit

    var body: some View {
        VisibleActivity { running in
            TimelineView(.animation(paused: !running)) { context in
                let turn = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.8) / 0.8
                ZStack {
                    Circle().stroke(color.opacity(0.18), lineWidth: 2)
                    Circle().trim(from: 0, to: 0.25)
                        .stroke(color.opacity(0.7), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(turn * 360))
                }
                .frame(width: 13, height: 13)
            }
        }
        .frame(width: 18, height: 18)
        .accessibilityHidden(true)
    }
}
