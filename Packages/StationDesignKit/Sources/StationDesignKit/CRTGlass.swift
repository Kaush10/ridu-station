import SwiftUI

nonisolated public enum CRTDepth: Hashable, Sendable {
    case strip, tile, card, hero

    var sheen: UInt32 { self == .hero ? 0xFFFFFF1F : 0xFFFFFF24 }
    var sheenEnd: CGFloat { self == .hero ? 0.30 : 0.32 }

    var shadows: [PublicShadow] {
        switch self {
        case .strip: [.inset(0, 0, 10, 0, 0x00000080), .inset(0, 0, 0, 1, 0x00000099), .inset(0, 1, 0, 0, 0xFFFFFF1F)]
        case .tile: [.inset(0, 0, 18, 0, 0x00000080), .inset(0, 0, 0, 1, 0x00000099), .inset(0, 1, 0, 0, 0xFFFFFF1F)]
        case .card: [.inset(0, 0, 24, 0, 0x00000080), .inset(0, 0, 0, 1, 0x00000099), .inset(0, 1, 0, 0, 0xFFFFFF1F)]
        case .hero: [.inset(0, 0, 40, 0, 0x000000A6), .inset(0, 2, 6, 0, 0x000000CC), .inset(0, 1, 0, 0, 0xFFFFFF1F)]
        }
    }
}

public struct CRTGlass: View, Equatable {
    private let radius: CGFloat
    private let depth: CRTDepth

    public init(radius: CGFloat, depth: CRTDepth = .tile) {
        self.radius = radius
        self.depth = depth
    }

    public var body: some View {
        let radius = radius, depth = depth
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            let shape = PublicShape.rounded(radius)
            let outline = shape.path(in: rect)
            PublicDraw.fill(&context, outline, in: rect, with: .stripes(angle: 180, color: Color(rgba: 0x0000002E), from: 0, to: 1, period: 3))
            PublicDraw.fill(&context, outline, in: rect, with: .linear(angle: 160, stops: [.init(color: Color(rgba: depth.sheen), location: 0),
                                                                                         .init(color: .clear, location: depth.sheenEnd)]))
            PublicDraw.insetShadows(&context, in: rect, shape: shape, shadows: depth.shadows)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

public extension View {
    func crtGlass(radius: CGFloat, depth: CRTDepth = .tile) -> some View {
        overlay { CRTGlass(radius: radius, depth: depth).equatable() }
    }
}

public struct CRTArt: View {
    private let url: URL?
    private let focus: UnitPoint
    private let radius: CGFloat
    private let depth: CRTDepth

    public init(_ url: URL?, focus: UnitPoint = .center, radius: CGFloat, depth: CRTDepth = .tile) {
        self.url = url
        self.focus = focus
        self.radius = radius
        self.depth = depth
    }

    public var body: some View {
        PublicRemoteImage(url, focus: focus)
            .clipShape(.rect(cornerRadius: radius))
            .crtGlass(radius: radius, depth: depth)
            .background(PublicColor.artGround, in: .rect(cornerRadius: radius))
    }
}

public struct PublicRemoteImage: View {
    let url: URL?
    let focus: UnitPoint
    let fit: Bool

    public init(_ url: URL?, focus: UnitPoint = .center, fit: Bool = false) {
        self.url = url
        self.focus = focus
        self.fit = fit
    }

    public var body: some View {
        Color.clear.overlay {
            AsyncImage(url: url, transaction: Transaction(animation: PublicMotion.reveal)) { phase in
                if let image = phase.image {
                    Group {
                        if fit {
                            image.resizable().scaledToFit()
                        } else {
                            GeometryReader { box in
                                image.resizable().scaledToFill()
                                    .frame(width: box.size.width, height: box.size.height, alignment: Alignment(horizontal: focus.horizontalAlignment, vertical: focus.verticalAlignment))
                            }
                        }
                    }
                    .transition(PublicReveal())
                }
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

/// Art arriving: opacity with a 4 pt blur clearing. Nothing moves, so Reduce Motion keeps it.
private struct PublicReveal: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .opacity(phase.isIdentity ? 1 : 0)
            .blur(radius: phase.isIdentity ? 0 : 4)
    }
}

private extension UnitPoint {
    var horizontalAlignment: HorizontalAlignment { x < 0.34 ? .leading : x > 0.66 ? .trailing : .center }
    var verticalAlignment: VerticalAlignment { y < 0.34 ? .top : y > 0.66 ? .bottom : .center }
}
