import SwiftUI

/// A rounded rectangle whose top-trailing corner is cut on a 45° line. With no cut the corner is round like the others,
/// and as `cut` grows toward the radius the round corner straightens into the cut, so both values animate.
nonisolated public struct ChamferedRect: Shape {
    public var radius: CGFloat
    public var cut: CGFloat

    public init(radius: CGFloat, cut: CGFloat = 0) {
        self.radius = radius
        self.cut = cut
    }

    public var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(radius, cut) }
        set {
            radius = newValue.first
            cut = newValue.second
        }
    }

    private var safeRadius: CGFloat {
        radius.isFinite ? max(0, radius) : 0
    }

    private var safeCut: CGFloat {
        cut.isFinite ? max(0, cut) : 0
    }

    /// How straight the top-trailing corner is: 0 round, 1 a straight cut.
    public var straightness: CGFloat {
        let cut = safeCut
        guard cut > 0 else { return 0 }
        let radius = safeRadius
        guard radius > 0 else { return 1 }
        let ratio = cut / radius
        return ratio.isFinite ? min(1, ratio) : 1
    }

    public func path(in rect: CGRect) -> Path {
        guard !rect.isNull, !rect.isInfinite, !rect.isEmpty,
              rect.origin.x.isFinite, rect.origin.y.isFinite,
              rect.size.width.isFinite, rect.size.height.isFinite,
              rect.size.width > 0, rect.size.height > 0,
              rect.minX.isFinite, rect.maxX.isFinite,
              rect.minY.isFinite, rect.maxY.isFinite
        else { return Path() }
        let limit = min(rect.width, rect.height) / 2
        guard limit.isFinite, limit > 0 else { return Path() }
        let r = min(safeRadius, limit)
        // SwiftUI clips to a system rounded rect with the layer's corner radius. Any other path costs a mask layer.
        if safeCut == 0 { return Path(roundedRect: rect, cornerRadius: r, style: .circular) }
        let corner = min(max(r, safeCut), limit)
        let t = straightness
        let quarterArcHandle: CGFloat = 0.5523
        let start = CGPoint(x: rect.maxX - corner, y: rect.minY)
        let end = CGPoint(x: rect.maxX, y: rect.minY + corner)
        let round1 = CGPoint(x: start.x + corner * quarterArcHandle, y: start.y)
        let round2 = CGPoint(x: end.x, y: end.y - corner * quarterArcHandle)
        let line1 = CGPoint(x: start.x + corner / 3, y: start.y + corner / 3)
        let line2 = CGPoint(x: end.x - corner / 3, y: end.y - corner / 3)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + r, y: rect.minY))
        path.addLine(to: start)
        path.addCurve(to: end, control1: mix(round1, line1, t), control2: mix(round2, line2, t))
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.maxY),
                    radius: r)
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: rect.minY),
                    radius: r)
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: rect.minY),
                    radius: r)
        path.closeSubpath()
        return path
    }

    private func mix(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }
}
