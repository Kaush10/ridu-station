import SwiftUI

public struct OLEDChromaSeal: View {
    nonisolated public enum PassSize: CGFloat, Sendable {
        case ticket = 64
        case peek = 36
    }

    nonisolated public enum Variant: Hashable, Sendable {
        case dailyPass(PassSize, claimed: Bool)
        case checkInReward(amount: Int)
        case claimedCheck
        case streakPip

        public var diameter: CGFloat {
            switch self {
            case .dailyPass(let size, _): size.rawValue
            case .checkInReward: 44
            case .claimedCheck: 20
            case .streakPip: 10
            }
        }

        var rim: CGFloat {
            switch self {
            case .dailyPass(.peek, _): 1.5
            case .dailyPass(.ticket, _), .checkInReward: 2
            case .claimedCheck, .streakPip: 1
            }
        }

        var isSealed: Bool {
            if case .dailyPass(_, false) = self { return true }
            return false
        }

        var label: String {
            switch self {
            case .dailyPass(_, let claimed): claimed ? "+90, claimed today" : "+90, available today"
            case .checkInReward(let amount): "Check-in reward, \(amount) Polychrome"
            case .claimedCheck: "Claimed"
            case .streakPip: "Streak day"
            }
        }
    }

    private let variant: Variant
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(_ variant: Variant) {
        self.variant = variant
    }

    public var body: some View {
        Group {
            if reduceMotion {
                face(turn: 0)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                    let period: Double = 12
                    let turn = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
                    face(turn: turn)
                }
            }
        }
        .frame(width: variant.diameter, height: variant.diameter)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(variant.label)
    }

    private func face(turn: Double) -> some View {
        let sealed = variant.isSealed
        let rimAngle = Angle.degrees(110 + (sealed ? 0 : turn * 360))
        let scale = variant.diameter / 64
        return ZStack {
            Circle()
                .fill(AngularGradient(stops: PublicColor.chromaRim, center: .center, angle: rimAngle))
                .overlay {
                    if sealed {
                        Circle().fill(PublicColor.chromaVeil)
                    }
                    rimGlints(turn: turn)
                        .clipShape(Circle())
                }
                .background {
                    Circle().strokeBorder(PublicColor.black.opacity(0.9), lineWidth: 1).padding(-1)
                }
                .shadow(color: PublicColor.chromaVioletGlow.opacity(sealed ? 0.4 : 1), radius: 14 * scale)
                .shadow(color: PublicColor.chromaMagentaGlow.opacity(sealed ? 0 : 1), radius: 30 * scale)
            ZStack {
                plate(turn: turn)
                inscription
            }
            .padding(variant.rim)
        }
    }

    private func rimGlints(turn: Double) -> some View {
        let sealed = variant.isSealed
        return Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = center.x - variant.rim / 2
            let glints: [(angle: Double, span: Double, alpha: Double)] = sealed
                ? [(20 + turn * 360, 16, 0.95)]
                : [(315, 27, 0.95), (135, 17, 0.5)]
            for glint in glints {
                let start = glint.angle - 90 - glint.span
                let end = glint.angle - 90 + glint.span
                let path = Path { path in
                    path.addArc(center: center, radius: radius, startAngle: .degrees(start),
                                endAngle: .degrees(end), clockwise: false)
                }
                let gradient = Gradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: PublicColor.white.opacity(glint.alpha), location: glint.span / 360),
                    .init(color: .clear, location: 2 * glint.span / 360),
                    .init(color: .clear, location: 1),
                ])
                context.stroke(path, with: .conicGradient(gradient, center: center, angle: .degrees(start)),
                               style: StrokeStyle(lineWidth: variant.rim, lineCap: .round))
            }
        }
    }

    private func plate(turn: Double) -> some View {
        let sealed = variant.isSealed
        let position = sealed ? 0.84 : 0.50 + 0.12 * sin(turn * 2 * .pi)
        let band = PublicColor.chromaBand.map {
            Gradient.Stop(color: $0.color.opacity(sealed ? 0.5 : 1), location: $0.location + position)
        }
        return PublicSurface(shape: .capsule,
                             paints: [.linear(angle: 155, stops: Self.plateStops), .linear(angle: 120, stops: band)],
                             shadows: [.inset(0, 0, 0, 1, 0x000000D9), .inset(0, 1.5, 0, 0, 0xFFFFFF3D),
                                       .inset(0, -2, 4, 0, 0x000000CC)])
            .overlay { specular }
    }

    private static let plateStops: [Gradient.Stop] = [
        .init(color: Color(rgba: 0x1A1C26FF), location: 0),
        .init(color: Color(rgba: 0x151720FF), location: 0.48),
        .init(color: Color(rgba: 0x111218FF), location: 1),
    ]

    private var specular: some View {
        Canvas { context, size in
            if variant == .streakPip {
                let point = CGRect(x: 2, y: 2, width: 2, height: 2)
                context.fill(Path(ellipseIn: point), with: .color(PublicColor.white.opacity(0.9)))
                return
            }

            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = center.x - (variant.diameter >= 44 ? 3 : 2)
            let path = Path { path in
                path.addArc(center: center, radius: radius, startAngle: .degrees(172), endAngle: .degrees(278), clockwise: false)
            }
            let gradient = Gradient(colors: [.clear, PublicColor.white.opacity(variant.isSealed ? 0.5 : 0.8), .clear])
            context.stroke(path,
                           with: .linearGradient(gradient, startPoint: CGPoint(x: 0, y: center.y),
                                                 endPoint: CGPoint(x: center.x, y: 0)),
                           style: StrokeStyle(lineWidth: variant.diameter >= 44 ? 1.5 : 1, lineCap: .round))
            if variant.diameter >= 44 {
                let scale = size.width / 60
                let spot = CGRect(x: -3.5 * scale, y: -1.25 * scale, width: 7 * scale, height: 2.5 * scale)
                context.translateBy(x: size.width * 0.29, y: size.height * 0.24)
                context.rotate(by: .degrees(-45))
                context.fill(Path(ellipseIn: spot), with: .color(PublicColor.white.opacity(variant.isSealed ? 0.55 : 0.85)))
            }
        }
    }

    @ViewBuilder private var inscription: some View {
        switch variant {
        case .dailyPass(let size, let claimed):
            VStack(spacing: 0) {
                figure("+90", size: size == .ticket ? 20 : 12)
                if claimed && size == .ticket {
                    Text("TODAY")
                        .fixedPublicFont(.text(7, .bold))
                        .tracking(1.7)
                        .foregroundStyle(PublicColor.chromaSilver[1])
                }
            }
        case .checkInReward(let amount):
            VStack(spacing: 0) {
                Image(systemName: "diamond.fill")
                    .fixedPublicFont(.symbol(17))
                    .foregroundStyle(silver)
                figure("×\(amount)", size: 11)
            }
        case .claimedCheck:
            Image(systemName: "checkmark")
                .fixedPublicFont(.symbol(10, .bold))
                .foregroundStyle(silver)
        case .streakPip:
            EmptyView()
        }
    }

    private var silver: LinearGradient {
        LinearGradient(colors: PublicColor.chromaSilver, startPoint: .top, endPoint: .bottom)
    }

    private func figure(_ value: String, size: CGFloat) -> some View {
        Text(value)
            .fixedPublicFont(.text(size, .semibold, expanded: true, tabular: true))
            .foregroundStyle(variant.isSealed ? AnyShapeStyle(PublicColor.chromaSealedInk) : AnyShapeStyle(silver))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}
