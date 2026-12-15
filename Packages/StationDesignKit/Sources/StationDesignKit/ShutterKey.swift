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

    func face(silver: Bool) -> [Int] {
        switch self {
        case .raised: silver ? ShutterColor.silver : ShutterColor.graphite
        case .held: silver ? ShutterColor.heldSilver : ShutterColor.heldGraphite
        case .working: ShutterColor.working
        case .confirmed: ShutterColor.confirmed
        case .disabled: ShutterColor.disabled
        }
    }
}

public extension View {
    func publicKeyReadout(_ phase: PublicKeyPhase, height: CGFloat = PublicMetric.key,
                          label: PublicTextStyle = PublicType.keyLabel) -> some View {
        HStack(spacing: 6) {
            if phase == .working { ShutterSpinner() }
            self
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .padding(.horizontal, 15)
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .modifier(ShutterKey(kind: .lit, height: height, label: label, ink: nil, phase: phase))
        .accessibilityElement(children: .combine)
    }
}

struct ShutterSpinner: View {
    @State private var visible = false

    var body: some View {
        Color.clear
            .frame(width: 14, height: 14)
            .overlay {
                if visible { ProgressView().controlSize(.small).tint(PublicColor.text) }
            }
            .accessibilityHidden(true)
            .task {
                do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
                withAnimation(PublicMotion.shutterContrast) { visible = true }
            }
    }
}

struct ShutterKey: ViewModifier {
    let kind: PublicKeyKind
    let height: CGFloat
    let label: PublicTextStyle
    let ink: Color?
    let phase: PublicKeyPhase
    @Environment(\.publicChromePressed) private var pressed
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var state: ShutterState { ShutterState(phase: phase, enabled: enabled, pressed: pressed) }
    private var silver: Bool { kind == .lit }
    private var compact: Bool { height < PublicMetric.key }
    private var rim: CGFloat { compact ? 2 : 4 }
    private var radius: CGFloat { compact ? 10 : PublicRadius.shutter }
    private var travel: CGFloat { compact ? 1 : 2 }

    private var foreground: Color {
        switch state {
        case .disabled: PublicColor.detail
        case .working: PublicColor.text
        case .confirmed: ShutterColor.receipt
        default: ink ?? (silver ? PublicColor.onLit : PublicColor.text)
        }
    }

    private var response: Animation {
        if reduced { return PublicMotion.shutterContrast }
        if state == .held { return PublicMotion.shutterDown }
        return state == .raised ? PublicMotion.shutterUp : PublicMotion.shutterResult
    }

    func body(content: Content) -> some View {
        let inset = rim + travel / 2
        let face = RoundedRectangle(cornerRadius: radius - rim, style: .continuous)
        let rail = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .publicText(label, color: foreground)
            .background {
                ZStack {
                    face.fill(silver ? ShutterColor.silverWall : ShutterColor.graphiteWall)
                        .offset(y: travel)
                        .opacity(state == .raised ? 1 : 0)
                    ShutterPlate(state: state, silver: silver, compact: compact)
                        .equatable()
                        .id(state)
                        .transition(.opacity)
                        .overlay {
                            if !reduced && phase == .ready && enabled {
                                ShutterReflection(raised: state == .raised, silver: silver, compact: compact)
                            }
                        }
                        .clipShape(face)
                        .overlay {
                            face.strokeBorder(PublicColor.white.opacity(state == .raised ? 0.14 : 0.04))
                        }
                }
                .padding(.horizontal, rim)
                .padding(.vertical, inset)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .offset(y: reduced ? 0 : state == .raised ? -travel / 2 : travel / 2)
            .background {
                let stops = silver ? ShutterColor.silverRail : ShutterColor.graphiteRail
                rail.fill(LinearGradient(stops: stops.shutterStops([0, 0.44, 0.59, 1]), startPoint: .top, endPoint: .bottom))
                    .overlay {
                        rail.fill(PublicColor.black.opacity(state == .confirmed || state == .disabled ? 0.77 : 0))
                    }
                    .overlay { rail.inset(by: rim / 2).strokeBorder(PublicColor.black.opacity(0.42), lineWidth: 0.75) }
                    .overlay { rail.stroke(PublicColor.black, lineWidth: 1) }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .animation(response, value: state)
    }
}

private extension Array where Element == Int {
    func shutterStops(_ positions: [CGFloat]) -> [Gradient.Stop] {
        zip(self, positions).map { Gradient.Stop(color: Color(rgba: UInt32($0) << 8 | 255), location: $1) }
    }
}

private struct ShutterPlate: View, Equatable {
    let state: ShutterState
    let silver: Bool
    let compact: Bool

    var body: some View {
        Canvas { context, size in
            let raised = state == .raised
            let rect = CGRect(origin: .zero, size: size)
            let colors = state.face(silver: silver)
            let gradient = Gradient(stops: colors.shutterStops(raised ? [0, 0.27, 0.64, 0.93] : [0, 1]))
            let end = CGPoint(x: raised ? size.width : 0, y: size.height)
            context.fill(Path(rect), with: .linearGradient(gradient, startPoint: .zero, endPoint: end))
            if raised {
                var grain = Path()
                for y in stride(from: CGFloat.zero, to: size.height, by: 2) {
                    grain.addRect(CGRect(x: 0, y: y, width: size.width, height: 1))
                }
                context.fill(grain, with: .color(PublicColor.white.opacity(silver ? 0.064 : 0.035)))
            }
            let light = raised ? PublicColor.white.opacity(silver ? 0.5 : 0.27) : PublicColor.black.opacity(0.45)
            context.fill(Path(rect), with: .linearGradient(Gradient(colors: [light, .clear]),
                         startPoint: .zero, endPoint: CGPoint(x: 0, y: raised ? 2 : 5)))
            context.fill(Path(rect), with: .linearGradient(Gradient(colors: [PublicColor.black.opacity(0.26), .clear]),
                         startPoint: CGPoint(x: 0, y: size.height), endPoint: CGPoint(x: 0, y: size.height - 2)))
            let mark: CGFloat = compact ? 10 : 14
            let inset: CGFloat = compact ? 4 : size.width < 150 ? 6 : 13
            for x in [inset, size.width - inset - 2] {
                let cut = CGRect(x: x, y: (size.height - mark) / 2, width: 2, height: mark)
                context.fill(Path(roundedRect: cut.offsetBy(dx: 1, dy: 0), cornerRadius: 1),
                             with: .color(PublicColor.white.opacity(0.17)))
                context.fill(Path(roundedRect: cut, cornerRadius: 1), with: .color(PublicColor.black.opacity(silver && raised ? 0.35 : 0.55)))
            }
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
    @State private var returning = false

    private var active: Bool {
        visible && scenePhase == .active && !scrollStates.contains(where: \.active)
    }

    private enum Light { case off, idle, release }

    private var light: Light {
        guard active && raised else { return .off }
        if returning { return .release }
        return !compact && ShutterLights.shared.lead == token ? .idle : .off
    }

    var body: some View {
        let mode = light
        GeometryReader { proxy in
            let width = proxy.size.width
            LinearGradient(colors: [.clear, PublicColor.white.opacity(silver ? 0.36 : 0.13), .clear],
                           startPoint: UnitPoint(x: 0, y: 0.3), endPoint: UnitPoint(x: 1, y: 0.7))
                .overlay(alignment: .top) {
                    LinearGradient(colors: [.clear, PublicColor.white.opacity(0.72), .clear],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(height: 1)
                }
                .frame(width: width * 0.36)
                .offset(x: width * (position - 0.18))
        }
        .onScrollVisibilityChange(threshold: 0.6) { visible = $0 }
        .onChange(of: active && !compact, initial: true) { _, eligible in
            ShutterLights.shared.update(token, silver: silver, visible: eligible)
        }
        .onDisappear { ShutterLights.shared.update(token, silver: silver, visible: false) }
        .onChange(of: raised) { _, up in returning = up && active }
        .onChange(of: active) { _, show in if !show { returning = false } }
        .task(id: mode) {
            withTransaction(Transaction(animation: nil)) { position = -0.2 }
            guard mode != .off else { return }
            do {
                if mode == .release {
                    try await Task.sleep(for: .milliseconds(16))
                    withAnimation(PublicMotion.shutterReturnLight) { position = 1.2 }
                    try await Task.sleep(for: .milliseconds(320))
                    returning = false
                } else {
                    while !Task.isCancelled {
                        try await Task.sleep(for: .seconds(Int.random(in: 8...12)))
                        guard !ProcessInfo.processInfo.isLowPowerModeEnabled else { continue }
                        withAnimation(PublicMotion.shutterIdleLight) { position = 1.2 }
                        try await Task.sleep(for: .milliseconds(940))
                        position = -0.2
                    }
                }
            } catch { return }
        }
    }
}
