import StationCore
import StationDesignKit
import SwiftUI

extension EnvironmentValues {
    @Entry var gradeLightVisible = true
}

private enum GradeLightBands {
    static let stops: [Gradient.Stop] = [
        .init(color: .clear, location: 0),
        .init(color: PublicColor.white.opacity(0.28), location: 0.31),
        .init(color: PublicColor.white.opacity(0.96), location: 0.34),
        .init(color: PublicColor.white.opacity(0.90), location: 0.53),
        .init(color: .clear, location: 0.55),
        .init(color: .clear, location: 0.62),
        .init(color: PublicColor.white.opacity(0.84), location: 0.64),
        .init(color: PublicColor.white.opacity(0.7), location: 0.69),
        .init(color: .clear, location: 0.71)
    ]
}

/// A slow shift in the foil continues between reflections. The bar catches the same light a beat later.
nonisolated struct GradeLightPose {
    let time: Double
    let drift: Double
    let reflection: Double

    init(tier: BuildGrade.Tier, elapsed: Double, delay: Double = 0) {
        let period = tier == .zero ? 4.2 : 5.2
        time = max(0, elapsed - delay).truncatingRemainder(dividingBy: period)
        drift = 0.22 * sin(2 * .pi * time / period)
        reflection = (time - 0.22) / 1.25
    }

    func glint(at peak: Double) -> Double {
        let distance = min(1, abs(time - peak) / 0.32)
        return 0.5 + 0.5 * cos(.pi * distance)
    }
}

struct GradeLight<Stencil: View>: View {
    enum Surface {
        case letters(raised: Bool), bar, disc(Int)

        var delay: Double {
            switch self {
            case .letters: 0
            case .bar: 0.28
            case .disc(let slot): Double(slot - 1) * 0.41
            }
        }
    }

    let tier: BuildGrade.Tier
    let surface: Surface
    @ViewBuilder let stencil: () -> Stencil
    @Environment(\.gradeLightVisible) private var visible
    @State private var accumulated: TimeInterval = 0
    @State private var resumedAt: Date?

    var body: some View {
        VisibleActivity(pausesWhileScrolling: true) { active in
            let running = active && visible
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !running)) { tick in
                let elapsed: Double = if running {
                    accumulated + max(0, tick.date.timeIntervalSince(resumedAt ?? tick.date))
                } else {
                    accumulated
                }
                let pose = GradeLightPose(tier: tier, elapsed: elapsed, delay: surface.delay)
                ZStack {
                    foil(pose)
                    if running { sparks(pose) }
                }
            }
            .onChange(of: running, initial: true) { _, on in
                if on {
                    if resumedAt == nil { resumedAt = .now }
                } else if let since = resumedAt {
                    accumulated += max(0, Date.now.timeIntervalSince(since))
                    resumedAt = nil
                }
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func foil(_ pose: GradeLightPose) -> some View {
        let raised = if case .letters(true) = surface { true } else { false }
        return stencil()
            .foregroundStyle(LinearGradient(colors: tier.foilColors,
                                             startPoint: UnitPoint(x: pose.drift - 0.09, y: 0.35),
                                             endPoint: UnitPoint(x: pose.drift + 1.09, y: 0.65)))
            .opacity(raised ? 0.60 : 0.94)
            .overlay {
                if (0...1).contains(pose.reflection) {
                    GeometryReader { box in
                        let x = 1.6 * pose.reflection - 0.3
                        let span = min(0.48, 52 / max(1, box.size.width))
                        let tilt = span * 0.42 * box.size.width / max(1, box.size.height)
                        stencil()
                            .foregroundStyle(LinearGradient(stops: GradeLightBands.stops,
                                startPoint: UnitPoint(x: x - span / 2, y: (1 - tilt) / 2),
                                endPoint: UnitPoint(x: x + span / 2, y: (1 + tilt) / 2)))
                            .frame(width: box.size.width, height: box.size.height)
                    }
                }
            }
    }

    private func sparks(_ pose: GradeLightPose) -> some View {
        let lightColor = tier.lightColor
        return Canvas { context, size in
            func star(_ x: Double, _ y: Double, _ radius: Double, _ peak: Double) {
                let strength = pose.glint(at: peak)
                guard strength > 0 else { return }
                let point = CGPoint(x: size.width * x, y: size.height * y)
                var light = context
                light.opacity = strength
                light.translateBy(x: point.x, y: point.y)
                let r = radius * (0.4 + 0.6 * strength)
                let halo = CGRect(x: -2 * r, y: -2 * r, width: 4 * r, height: 4 * r)
                light.fill(Path(ellipseIn: halo), with: .radialGradient(
                    Gradient(colors: [PublicColor.white, lightColor.opacity(0.6), .clear]),
                    center: .zero, startRadius: 0, endRadius: r * 2))
                var star = Path()
                star.move(to: CGPoint(x: 0, y: -r))
                for tip in [CGPoint(x: r * 0.78, y: 0), CGPoint(x: 0, y: r),
                            CGPoint(x: -r * 0.78, y: 0), CGPoint(x: 0, y: -r)] {
                    star.addQuadCurve(to: tip, control: .zero)
                }
                light.fill(star, with: .color(PublicColor.white))
            }
            switch surface {
            case .letters:
                let radius = min(8, size.height * 0.16)
                star(0.14, 0.22, radius, 0.58)
                star(0.91, 0.72, radius * 0.78, 1.23)
                if tier == .zero { star(0.58, 0.21, radius * 0.62, 2.56) }
            case .disc:
                star(0.81, 0.19, 4.6, 1.12)
            case .bar:
                star(0.97, 0.5, 4, 1.34)
            }
        }
    }
}
