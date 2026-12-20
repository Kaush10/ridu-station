import SwiftUI

nonisolated public enum PublicKeyPhase: Equatable, Sendable {
    case ready, working, confirmed
}

nonisolated enum ShutterState: Equatable {
    case raised, held, working, confirmed, disabled

    init(phase: PublicKeyPhase, enabled: Bool, pressed: Bool) {
        switch phase {
        case .working: self = .working
        case .confirmed: self = .confirmed
        case .ready: self = !enabled ? .disabled : pressed ? .held : .raised
        }
    }

    var recessed: Bool { self != .raised }
    var readout: Bool { self == .confirmed || self == .disabled }

    var readoutColors: [Int] {
        self == .confirmed ? ShutterColor.confirmed : ShutterColor.disabled
    }
}

public extension View {
    func publicKeyReadout(_ phase: PublicKeyPhase, kind: PublicKeyKind = .lit, height: CGFloat = PublicMetric.key,
                          label: PublicTextStyle = PublicType.keyLabel) -> some View {
        HStack(spacing: 6) {
            if phase == .working { ShutterSpinner(kind: kind) }
            self
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .padding(.horizontal, 15)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .modifier(ShutterKey(kind: kind, height: height, label: label, ink: nil, phase: phase))
        .accessibilityElement(children: .combine)
    }
}

struct ShutterSpinner: View {
    let kind: PublicKeyKind

    var body: some View {
        ProgressView().controlSize(.small).tint(kind.ink)
            .frame(width: 14, height: 14)
            .accessibilityHidden(true)
    }
}

struct ShutterKey: ViewModifier {
    let kind: PublicKeyKind
    let height: CGFloat
    let label: PublicTextStyle
    let ink: Color?
    let phase: PublicKeyPhase
    @Environment(\.publicChromePressed) private var pressed
    @Environment(\.stationSheetSurface) private var surface
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var state: ShutterState { ShutterState(phase: phase, enabled: enabled, pressed: pressed) }
    private var flat: Bool { surface == .glass }
    private var silver: Bool { kind == .lit }
    private var compact: Bool { height < PublicMetric.key }
    private var rim: CGFloat { compact ? 2 : 4 }
    private var radius: CGFloat { compact ? 10 : PublicRadius.shutter }
    private var travel: CGFloat { compact ? 1 : 2 }

    private var readoutInk: Color {
        switch state {
        case .disabled: PublicColor.detail
        case .confirmed: ShutterColor.receipt
        default: PublicColor.text
        }
    }

    private var response: Animation {
        if flat || reduced { return PublicMotion.shutterContrast }
        if state == .held { return PublicMotion.shutterDown }
        return state == .raised ? PublicMotion.shutterUp : PublicMotion.shutterResult
    }

    func body(content: Content) -> some View {
        // Reduce Motion keeps the plate seated, so a press only changes its light.
        let seated = state.recessed || reduced
        // Raised, the plate and the wall under it fill the housing together. Recessed, the wall is hidden, so the plate
        // sits in the middle with the same gap on all four sides.
        let face = ShutterFace(radius: radius - rim, travel: travel, recess: seated ? 1 : 0)
        let rail = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .animation(nil, value: state)
            .modifier(ShutterLabel(style: label, ink: ink ?? kind.ink,
                                   readoutInk: readoutInk, opacity: state.readout ? 1 : 0))
            .background {
                if flat {
                    PublicSurface.glassKey(shape: .continuous(radius))
                        .background { rail.fill(PublicColor.white.opacity(silver && !state.readout ? 0.8 : 0)) }
                        .overlay { rail.fill(PublicColor.black.opacity(state.recessed ? 0.12 : 0)) }
                        .overlay {
                            rail.fill(LinearGradient(stops: state.readoutColors.shutterStops([0, 1]),
                                                     startPoint: .top, endPoint: .bottom))
                                .opacity(state.readout ? 0.94 : 0)
                        }
                } else {
                    ZStack {
                        face.fill(silver ? ShutterColor.silverWall : ShutterColor.graphiteWall)
                            .offset(y: travel)
                            .opacity(seated ? 0 : 1)
                        // A dark face painted over the bright plate lets the plate show through its antialiased edge, so
                        // the two trade places instead.
                        face.fill(LinearGradient(stops: state.readoutColors.shutterStops([0, 1]),
                                                 startPoint: .top, endPoint: .bottom))
                            .opacity(state.readout ? 1 : 0)
                        // Keep the grain and engraving on one opaque plate for the full gesture.
                        ShutterPlate(silver: silver, compact: compact)
                            .equatable()
                            .overlay {
                                LinearGradient(colors: [PublicColor.black.opacity(0.35), PublicColor.black.opacity(silver ? 0.07 : 0.12)],
                                               startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.23))
                                    .opacity(state.recessed ? 1 : 0)
                            }
                            .overlay {
                                if !reduced && phase == .ready && enabled {
                                    ShutterReflection(raised: state == .raised, silver: silver, compact: compact)
                                }
                            }
                            .padding(.bottom, travel)
                            .offset(y: travel / 2)
                            .clipShape(face)
                            .opacity(state.readout ? 0 : 1)
                        face.strokeBorder(PublicColor.white.opacity(state == .raised ? 0.14 : 0.04))
                    }
                    .padding(rim)
                }
            }
            // The label and plate travel as one piece.
            .offset(y: flat || seated ? 0 : -travel / 2)
            .background {
                if !flat {
                    let stops = silver ? ShutterColor.silverRail : ShutterColor.graphiteRail
                    rail.fill(LinearGradient(stops: stops.shutterStops([0, 0.44, 0.59, 1]), startPoint: .top, endPoint: .bottom))
                        .overlay {
                            rail.fill(PublicColor.black.opacity(state == .confirmed || state == .disabled ? 0.77 : 0))
                        }
                        .overlay { rail.inset(by: rim / 2).strokeBorder(PublicColor.black.opacity(0.42), lineWidth: 0.75) }
                        .overlay { rail.stroke(PublicColor.black, lineWidth: 1) }
                }
            }
            .animation(response, value: state)
    }
}

struct ShutterFace: InsettableShape {
    let radius: CGFloat
    let travel: CGFloat
    var recess: CGFloat
    var border: CGFloat = 0

    nonisolated var animatableData: CGFloat {
        get { recess }
        set { recess = newValue }
    }

    nonisolated func path(in rect: CGRect) -> Path {
        guard rect.isDrawableRect, radius.isFinite, travel.isFinite, recess.isFinite, border.isFinite else { return Path() }
        let side = recess + border
        let face = rect.insetBy(dx: side, dy: side + travel / 2 * (1 - recess))
        guard face.isDrawableRect else { return Path() }
        return Path(roundedRect: face, cornerRadius: max(0, radius - side), style: .continuous)
    }

    nonisolated func inset(by amount: CGFloat) -> ShutterFace {
        var face = self
        face.border += amount
        return face
    }
}

// Crossfading black and white type makes the letters disappear against the plate halfway through.
// Switch inks at the same point in the plate's fade, including when a short request reverses it.
private struct ShutterLabel: ViewModifier, Animatable {
    let style: PublicTextStyle
    let ink: Color
    let readoutInk: Color
    var opacity: Double

    nonisolated var animatableData: Double {
        get { opacity }
        set { opacity = newValue }
    }

    func body(content: Content) -> some View {
        content.publicText(style, color: opacity < 0.56 ? ink : readoutInk)
            .animation(nil, value: opacity < 0.56)
    }
}

extension Array where Element == Int {
    func shutterStops(_ positions: [CGFloat]) -> [Gradient.Stop] {
        zip(self, positions).map {
            Gradient.Stop(color: Color(rgba: UInt32(truncatingIfNeeded: $0 & 0xFF_FFFF) << 8 | 255), location: $1)
        }
    }
}

struct ShutterPlate: View, Equatable {
    let silver: Bool
    let compact: Bool

    static func grain(in size: CGSize) -> Path {
        guard size.isDrawableSize else { return Path() }
        var grain = Path()
        for y in stride(from: CGFloat.zero, to: size.height, by: 2).prefix(PublicDraw.maxStripeCount) {
            grain.addRect(CGRect(x: 0, y: y, width: size.width, height: 1))
        }
        return grain
    }

    var body: some View {
        Canvas { context, size in
            guard size.isDrawableSize else { return }
            let rect = CGRect(origin: .zero, size: size)
            context.fill(Self.grain(in: size), with: .color(PublicColor.white.opacity(silver ? 0.064 : 0.035)))
            let light = PublicColor.white.opacity(silver ? 0.5 : 0.27)
            context.fill(Path(rect), with: .linearGradient(Gradient(colors: [light, .clear]),
                         startPoint: .zero, endPoint: CGPoint(x: 0, y: 2)))
            context.fill(Path(rect), with: .linearGradient(Gradient(colors: [PublicColor.black.opacity(0.26), .clear]),
                         startPoint: CGPoint(x: 0, y: size.height), endPoint: CGPoint(x: 0, y: size.height - 2)))
            guard !compact || size.width >= 130 else { return }
            let mark: CGFloat = compact ? 10 : 14
            let inset: CGFloat = compact ? 4 : size.width < 150 ? 6 : 13
            for x in [inset, size.width - inset - 2] {
                let cut = CGRect(x: x, y: (size.height - mark) / 2, width: 2, height: mark)
                context.fill(Path(roundedRect: cut.offsetBy(dx: 1, dy: 0), cornerRadius: 1),
                             with: .color(PublicColor.white.opacity(0.17)))
                context.fill(Path(roundedRect: cut, cornerRadius: 1), with: .color(PublicColor.black.opacity(silver ? 0.35 : 0.55)))
            }
        }
        // Keep the opaque metal underneath even while Canvas redraws the engraving.
        .background {
            let colors = silver ? ShutterColor.silver : ShutterColor.graphite
            LinearGradient(stops: colors.shutterStops([0, 0.27, 0.64, 0.93]), startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
}

@Observable final class ShutterLights {
    static let shared = ShutterLights()
    private(set) var lead: UUID?
    @ObservationIgnored private var keys: [(id: UUID, silver: Bool)] = []

    func update(_ id: UUID, silver: Bool, visible: Bool) {
        keys.removeAll { $0.id == id }
        if visible { keys.append((id, silver)) }
        let next = keys.last(where: \.silver)?.id ?? keys.last?.id
        if next != lead { lead = next }
    }
}

private struct ShutterReflection: View {
    let raised: Bool
    let silver: Bool
    let compact: Bool
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.oledScrollStates) private var scrollStates
    @State private var visible = true
    @State private var token = UUID()
    @State private var position: CGFloat = -0.2

    private var active: Bool {
        visible && scenePhase == .active && !scrollStates.contains(where: \.active)
    }

    var body: some View {
        let illuminate = active && raised && !compact && ShutterLights.shared.lead == token
        GeometryReader { proxy in
            let width = proxy.size.width
            LinearGradient(colors: [.clear, PublicColor.white.opacity(silver ? 0.19 : 0.085), .clear],
                           startPoint: UnitPoint(x: 0, y: 0.3), endPoint: UnitPoint(x: 1, y: 0.7))
                .overlay(alignment: .top) {
                    LinearGradient(colors: [.clear, PublicColor.white.opacity(0.45), .clear],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(height: 1)
                }
                .frame(width: width * 0.36)
                .offset(x: width * (position - 0.18))
        }
        .opacity(illuminate ? 1 : 0)
        .onChange(of: illuminate) { _, on in
            if !on {
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) { position = -0.2 }
            }
        }
        .onScrollVisibilityChange(threshold: 0.6) { visible = $0 }
        .onChange(of: active && !compact, initial: true) { _, eligible in
            ShutterLights.shared.update(token, silver: silver, visible: eligible)
        }
        .onDisappear { ShutterLights.shared.update(token, silver: silver, visible: false) }
        .task(id: illuminate) {
            guard illuminate else { return }
            do {
                while !Task.isCancelled {
                    try await Task.sleep(for: .seconds(Int.random(in: 8...12)))
                    guard !ProcessInfo.processInfo.isLowPowerModeEnabled else { continue }
                    withAnimation(PublicMotion.shutterIdleLight) { position = 1.2 }
                    try await Task.sleep(for: .milliseconds(940))
                    position = -0.2
                }
            } catch {}
        }
    }
}
