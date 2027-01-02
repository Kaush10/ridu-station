import SwiftUI
import Synchronization

nonisolated public struct AssaultSeal: Shape {
    private struct PathKey: Hashable, Sendable {
        let midXBits: UInt64
        let midYBits: UInt64
        let scaleBits: UInt64

        @inline(__always)
        init(midX: CGFloat, midY: CGFloat, scale: CGFloat) {
            midXBits = midX == 0 ? 0 : UInt64(midX.bitPattern)
            midYBits = midY == 0 ? 0 : UInt64(midY.bitPattern)
            scaleBits = scale == 0 ? 0 : UInt64(scale.bitPattern)
        }

        @inline(__always)
        func hash(into hasher: inout Hasher) {
            let mixed = (midXBits &* 0x9E37_79B9_7F4A_7C15)
                ^ (midYBits &* 0xBF58_476D_1CE4_E5B9)
                ^ (scaleBits &* 0x94D0_49BB_1331_11EB)
            hasher.combine(mixed)
        }
    }

    private struct PathCache {
        var lastKey: PathKey?
        var lastPath: Path?
        var entries: [PathKey: Path] = [:]
        var order: [PathKey] = []

        @inline(__always)
        mutating func path(for key: PathKey, build: () -> Path) -> Path {
            if lastKey == key, let lastPath { return lastPath }
            if let cached = entries[key] {
                lastKey = key
                lastPath = cached
                return cached
            }
            let built = build()
            if entries.count >= 16, !order.isEmpty {
                let evicted = order.removeFirst()
                entries.removeValue(forKey: evicted)
                if lastKey == evicted {
                    lastKey = nil
                    lastPath = nil
                }
            }
            entries[key] = built
            order.append(key)
            lastKey = key
            lastPath = built
            return built
        }
    }

    private static let scaledCache = Mutex(PathCache())

    private static let unitSeal: Path = {
        var seal = Path(ellipseIn: CGRect(x: 5.8, y: 5.8, width: 52.4, height: 52.4))
            .strokedPath(StrokeStyle(lineWidth: 5.2))
        var star = Path()
        star.move(to: CGPoint(x: 32, y: 13))
        star.addCurve(to: CGPoint(x: 51, y: 32), control1: CGPoint(x: 33.67, y: 26.86), control2: CGPoint(x: 37.14, y: 30.33))
        star.addCurve(to: CGPoint(x: 32, y: 51), control1: CGPoint(x: 37.14, y: 33.67), control2: CGPoint(x: 33.67, y: 37.14))
        star.addCurve(to: CGPoint(x: 13, y: 32), control1: CGPoint(x: 30.33, y: 37.14), control2: CGPoint(x: 26.86, y: 33.67))
        star.addCurve(to: CGPoint(x: 32, y: 13), control1: CGPoint(x: 26.86, y: 30.33), control2: CGPoint(x: 30.33, y: 26.86))
        star.closeSubpath()
        var arc = Path()
        arc.addArc(center: CGPoint(x: 32, y: 32), radius: 17.4,
                   startAngle: .degrees(-89.012), endAngle: .degrees(-155.02), clockwise: true)
        let quadrant = arc.strokedPath(StrokeStyle(lineWidth: 3.6))
        func turn(_ degrees: Double) -> CGAffineTransform {
            CGAffineTransform(translationX: 32, y: 32).rotated(by: degrees * .pi / 180).translatedBy(x: -32, y: -32)
        }
        seal.addPath(star, transform: turn(8))
        for angle in [8.0, 98, 188, 278] { seal.addPath(quadrant, transform: turn(angle)) }
        return seal
    }()

    public init() {}

    public func path(in rect: CGRect) -> Path {
        guard rect.isDrawableRect else { return Path() }
        let scale = min(rect.width, rect.height) / 64
        let key = PathKey(midX: rect.midX, midY: rect.midY, scale: scale)
        return Self.scaledCache.withLock { cache in
            cache.path(for: key) {
                Self.unitSeal.applying(
                    CGAffineTransform(translationX: rect.midX, y: rect.midY)
                        .scaledBy(x: scale, y: scale).translatedBy(x: -32, y: -32)
                )
            }
        }
    }
}

public struct AssaultMedallion: View {
    let earned: Bool
    let size: CGFloat
    let monochrome: Bool

    public init(earned: Bool = true, size: CGFloat = 14, monochrome: Bool = false) {
        self.earned = earned
        self.size = size.isFinite ? max(0, size) : 0
        self.monochrome = monochrome
    }

    public var body: some View {
        Group {
            if monochrome {
                AssaultSeal().opacity(earned ? 1 : 0.35)
            } else {
                let colors = earned ? MarkInk.gold : MarkInk.steel
                ZStack {
                    Circle().fill(MarkInk.channel).scaleEffect(31 / 32)
                    AssaultSeal().fill(LinearGradient(stops: [
                        .init(color: colors[0], location: 0), .init(color: colors[1], location: 0.52),
                        .init(color: colors[2], location: 1)
                    ], startPoint: UnitPoint(x: 0.5, y: 0.0625), endPoint: UnitPoint(x: 0.5, y: 0.9375)))
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(earned ? "Earned star" : "Unearned star")
    }
}

public struct ShiyuMark: View {
    let rank: String
    let size: CGFloat
    let monochrome: Bool

    public init(_ rank: String, size: CGFloat = 20, monochrome: Bool = false) {
        self.rank = rank
        self.size = size.isFinite ? max(0, size) : 0
        self.monochrome = monochrome
    }

    public var body: some View {
        let content = ZStack {
            Path { path in
                path.addLines([CGPoint(x: 24, y: 4), CGPoint(x: 98, y: 4), CGPoint(x: 82, y: 81),
                               CGPoint(x: 68, y: 96), CGPoint(x: 2, y: 96), CGPoint(x: 18, y: 15)])
                path.closeSubpath()
            }
            .transform(CGAffineTransform(scaleX: size / 100, y: size / 100))
            .foregroundStyle(monochrome ? AnyShapeStyle(.foreground) : AnyShapeStyle(rank == "B" ? MarkInk.steel[0] :
                rank == "A" ? MarkInk.blue : MarkInk.green))
            Text(rank)
                .font(MarkInk.font(size * (rank.count == 1 ? 0.68 : 0.48)))
                .foregroundStyle(MarkInk.channel)
                .blendMode(monochrome ? .destinationOut : .normal)
        }
        .frame(width: size, height: size)
        .accessibilityLabel("Rank \(rank)")
        if monochrome {
            content.compositingGroup()
        } else {
            content
        }
    }
}
