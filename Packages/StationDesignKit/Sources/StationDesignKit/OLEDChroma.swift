import Foundation
import SwiftUI
#if os(iOS) && canImport(CoreMotion)
import CoreMotion
#endif

nonisolated public struct OLEDChromaTilt: Equatable, Sendable {
    public static let maxAngle: Double = 15
    public static let lowPassAlpha: Double = 0.15
    public static let rest = OLEDChromaTilt(roll: 0, pitch: 0)

    public let roll: Double
    public let pitch: Double

    public init(roll: Double, pitch: Double) {
        self.roll = Self.clamp(roll)
        self.pitch = Self.clamp(pitch)
    }

    public static func fromRadians(roll: Double, pitch: Double) -> OLEDChromaTilt {
        OLEDChromaTilt(roll: roll * 180 / .pi, pitch: pitch * 180 / .pi)
    }

    public static func idleDrift(phase: Double) -> OLEDChromaTilt {
        let radians = phase * 2 * .pi
        return OLEDChromaTilt(roll: 9 * sin(radians), pitch: 5 * cos(radians))
    }

    public func smoothed(toward target: OLEDChromaTilt, alpha: Double = Self.lowPassAlpha) -> OLEDChromaTilt {
        let factor = min(max(alpha, 0), 1)
        return OLEDChromaTilt(
            roll: roll + (target.roll - roll) * factor,
            pitch: pitch + (target.pitch - pitch) * factor
        )
    }

    public func rimAngleDegrees(sealed: Bool) -> Double {
        sealed ? 110 : 110 + 2 * roll
    }

    public func rimGlintOffsetDegrees(sealed: Bool) -> Double {
        sealed ? 0 : roll * 0.6
    }

    public func causticCenter(sealed: Bool) -> Double {
        sealed ? 0.84 : 0.50 + (roll / Self.maxAngle) * 0.20
    }

    public func specularOffset(scale: CGFloat) -> CGSize {
        CGSize(
            width: CGFloat(roll / Self.maxAngle) * 1.5 * scale,
            height: CGFloat(pitch / Self.maxAngle) * 2.0 * scale
        )
    }

    private static func clamp(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, -maxAngle), maxAngle)
    }
}

nonisolated struct OLEDChromaMotionLifecycle: Sendable {
    private(set) var tokens: Set<UUID> = []
    var isRunning: Bool { !tokens.isEmpty }

    mutating func acquire(_ token: UUID) -> Bool {
        let wasEmpty = tokens.isEmpty
        tokens.insert(token)
        return wasEmpty
    }

    mutating func release(_ token: UUID) -> Bool {
        tokens.remove(token) != nil && tokens.isEmpty
    }
}

enum OLEDChromaActivity: Equatable {
    case still
    case paused
    case running

    init(visible: Bool, lowPower: Bool, scrolling: Bool) {
        self = if !visible || lowPower { .still } else if scrolling { .paused } else { .running }
    }
}

private extension EnvironmentValues {
    @Entry var oledChromaScrolling = false
}

private struct OLEDChromaScrollActivity: ViewModifier {
    @Environment(\.oledChromaScrolling) private var ancestorScrolling
    @State private var scrolling = false

    func body(content: Content) -> some View {
        content
            .environment(\.oledChromaScrolling, ancestorScrolling || scrolling)
            .onScrollPhaseChange { _, phase in
                let active = phase != .idle
                if scrolling != active { scrolling = active }
            }
    }
}

public extension View {
    func pausesOLEDChromaWhileScrolling() -> some View {
        modifier(OLEDChromaScrollActivity())
    }
}

@Observable final class OLEDChromaMotion {
    static let shared = OLEDChromaMotion()

    private(set) var tilt = OLEDChromaTilt.rest
    private(set) var isHardwareRunning = false
    @ObservationIgnored private var lifecycle = OLEDChromaMotionLifecycle()
    #if os(iOS) && canImport(CoreMotion)
    @ObservationIgnored private let manager = CMMotionManager()
    #endif

    var hasActiveFaces: Bool { lifecycle.isRunning }

    func setActivity(_ activity: OLEDChromaActivity, for token: UUID) {
        if activity == .running {
            if lifecycle.acquire(token) { startUpdates() }
        } else {
            release(token)
        }
    }

    func release(_ token: UUID) {
        if lifecycle.release(token) { stopUpdates() }
    }

    private func startUpdates() {
        #if os(iOS) && canImport(CoreMotion)
        guard manager.isDeviceMotionAvailable else {
            isHardwareRunning = false
            return
        }
        manager.deviceMotionUpdateInterval = 1.0 / 30.0
        isHardwareRunning = true
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, self.hasActiveFaces, let attitude = motion?.attitude else { return }
            let target = OLEDChromaTilt.fromRadians(roll: attitude.roll, pitch: attitude.pitch)
            self.tilt = self.tilt.smoothed(toward: target)
        }
        #else
        isHardwareRunning = false
        #endif
    }

    private func stopUpdates() {
        #if os(iOS) && canImport(CoreMotion)
        if manager.isDeviceMotionActive {
            manager.stopDeviceMotionUpdates()
        }
        #endif
        isHardwareRunning = false
        tilt = .rest
    }
}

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

    public init(_ variant: Variant) {
        self.variant = variant
    }

    static func animationSchedule(for phase: ScenePhase, activity: OLEDChromaActivity = .running) -> AnimationTimelineSchedule {
        .animation(minimumInterval: 1.0 / 30, paused: phase != .active || activity != .running)
    }

    public var body: some View {
        VisibleActivity(checksBothScrollAxes: true) { visible in
            OLEDChromaFace(variant: variant, visible: visible)
        }
        .background { rimGlow }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(variant.label)
    }

    private var rimGlow: some View {
        let sealed = variant.isSealed
        let scale = variant.diameter / 64
        let innerRadius = variant.diameter / 2
        let violetOuter = innerRadius + 24 * scale
        let magentaOuter = innerRadius + 44 * scale
        return ZStack {
            if !sealed {
                Circle()
                    .fill(RadialGradient(
                        stops: [
                            .init(color: PublicColor.chromaMagentaGlow, location: 0),
                            .init(color: PublicColor.chromaMagentaGlow.opacity(0.35), location: 0.48),
                            .init(color: .clear, location: 1),
                        ],
                        center: .center,
                        startRadius: innerRadius * 0.85,
                        endRadius: magentaOuter
                    ))
                    .frame(width: magentaOuter * 2, height: magentaOuter * 2)
            }
            Circle()
                .fill(RadialGradient(
                    stops: [
                        .init(color: PublicColor.chromaVioletGlow.opacity(sealed ? 0.4 : 1), location: 0),
                        .init(color: PublicColor.chromaVioletGlow.opacity(sealed ? 0.16 : 0.42), location: 0.42),
                        .init(color: .clear, location: 1),
                    ],
                    center: .center,
                    startRadius: innerRadius * 0.72,
                    endRadius: violetOuter
                ))
                .frame(width: violetOuter * 2, height: violetOuter * 2)
        }
        .allowsHitTesting(false)
    }
}

private struct OLEDChromaFace: View {
    let variant: OLEDChromaSeal.Variant
    let visible: Bool
    @State private var token = UUID()
    @State private var isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var frozen = Pose.rest
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.oledChromaScrolling) private var scrolling

    var body: some View {
        let motion = OLEDChromaMotion.shared
        let activity = OLEDChromaActivity(visible: visible, lowPower: isLowPower, scrolling: scrolling)
        Group {
            if activity == .running {
                if motion.isHardwareRunning && !variant.isSealed {
                    face(tilt: motion.tilt, sparkTurn: 0)
                } else {
                    TimelineView(OLEDChromaSeal.animationSchedule(for: scenePhase, activity: activity)) { context in
                        let pose = Pose.sample(at: context.date, tilt: motion.isHardwareRunning ? motion.tilt : nil)
                        face(tilt: pose.tilt, sparkTurn: pose.sparkTurn)
                    }
                }
            } else {
                let pose = activity == .paused ? frozen : .rest
                face(tilt: pose.tilt, sparkTurn: pose.sparkTurn)
            }
        }
        .frame(width: variant.diameter, height: variant.diameter)
        .onChange(of: activity, initial: true) { old, new in
            if old == .running && new == .paused {
                frozen = Pose.sample(at: .now, tilt: motion.isHardwareRunning ? motion.tilt : nil)
            } else {
                frozen = .rest
            }
            motion.setActivity(new, for: token)
        }
        .onDisappear { motion.release(token) }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }

    private struct Pose {
        let tilt: OLEDChromaTilt
        let sparkTurn: Double

        static let rest = Pose(tilt: .rest, sparkTurn: 0)

        static func sample(at date: Date, tilt: OLEDChromaTilt?) -> Pose {
            let now = date.timeIntervalSinceReferenceDate
            return Pose(tilt: tilt ?? .idleDrift(phase: now.truncatingRemainder(dividingBy: 12) / 12),
                        sparkTurn: now.truncatingRemainder(dividingBy: 3.2) / 3.2)
        }
    }

    private func face(tilt: OLEDChromaTilt, sparkTurn: Double) -> some View {
        let sealed = variant.isSealed
        return ZStack {
            Circle()
                .fill(AngularGradient(stops: PublicColor.chromaRim, center: .center, angle: .degrees(110)))
                .rotationEffect(.degrees(tilt.rimAngleDegrees(sealed: sealed) - 110))
                .overlay {
                    if sealed {
                        Circle().fill(PublicColor.chromaVeil)
                    }
                    rimGlints
                        .rotationEffect(.degrees(sealed ? sparkTurn * 360 : tilt.rimGlintOffsetDegrees(sealed: false)))
                        .clipShape(Circle())
                }
                .background {
                    Circle().strokeBorder(PublicColor.black.opacity(0.9), lineWidth: 1).padding(-1)
                }
            ZStack {
                OLEDChromaPlate(variant: variant, tilt: tilt)
                inscription
            }
            .padding(variant.rim)
        }
    }

    private var rimGlints: some View {
        let glints: [(angle: Double, span: Double, alpha: Double)] = variant.isSealed
            ? [(20, 16, 0.95)] : [(315, 27, 0.95), (135, 17, 0.5)]
        return ZStack {
            ForEach(glints.indices, id: \.self) { index in
                let glint = glints[index]
                let gradient = AngularGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: PublicColor.white.opacity(glint.alpha), location: glint.span / 360),
                    .init(color: .clear, location: 2 * glint.span / 360),
                    .init(color: .clear, location: 1),
                ], center: .center)
                Circle().trim(from: 0, to: 2 * glint.span / 360)
                    .stroke(gradient, style: StrokeStyle(lineWidth: variant.rim, lineCap: .round))
                    .padding(variant.rim / 2)
                    .rotationEffect(.degrees(glint.angle - 90 - glint.span))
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
            VStack(spacing: 1) {
                Image(systemName: "diamond.fill")
                    .fixedPublicFont(.symbol(13, .semibold))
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

struct OLEDChromaPlate: View {
    let variant: OLEDChromaSeal.Variant
    let tilt: OLEDChromaTilt
    let surface = OLEDChromaPlate.base

    private static let base = PublicSurface(shape: .capsule, paints: [.linear(angle: 155, stops: [
        .init(color: Color(rgba: 0x1A1C26FF), location: 0),
        .init(color: Color(rgba: 0x151720FF), location: 0.48),
        .init(color: Color(rgba: 0x111218FF), location: 1),
    ])])
    private static let bevel = PublicSurface(shape: .capsule, paints: [],
        shadows: [.inset(0, 0, 0, 1, 0x000000D9), .inset(0, 1.5, 0, 0, 0xFFFFFF3D), .inset(0, -2, 4, 0, 0x000000CC)])

    private static let bandLine = PublicDraw.gradientLine(angle: 120, in: CGRect(x: 0, y: 0, width: 1, height: 1))
    private static let band = LinearGradient(
        stops: PublicColor.chromaBand.map { .init(color: $0.color, location: 0.5 + $0.location / 2) },
        startPoint: UnitPoint(x: bandLine.start.x, y: bandLine.start.y),
        endPoint: UnitPoint(x: bandLine.end.x, y: bandLine.end.y)
    )

    private var diameter: CGFloat { variant.diameter - 2 * variant.rim }

    var body: some View {
        let travel = tilt.causticCenter(sealed: variant.isSealed) - 0.5
        surface.equatable()
            .overlay {
                Self.band
                    .frame(width: 2 * diameter, height: 2 * diameter)
                    .offset(x: travel * diameter * (Self.bandLine.end.x - Self.bandLine.start.x),
                            y: travel * diameter * (Self.bandLine.end.y - Self.bandLine.start.y))
                    .frame(width: diameter, height: diameter)
                    .clipShape(Circle())
                    .opacity(variant.isSealed ? 0.5 : 1)
            }
            .overlay { Self.bevel.equatable() }
            .overlay(alignment: .topLeading) { specular }
    }

    @ViewBuilder private var specular: some View {
        if variant == .streakPip {
            Circle().fill(PublicColor.white.opacity(0.9)).frame(width: 2, height: 2).offset(x: 2, y: 2)
        } else {
            let large = variant.diameter >= 44
            let inset: CGFloat = large ? 3 : 2
            let gradientEdge = -inset / (diameter - 2 * inset)
            Circle().trim(from: 172.0 / 360, to: 278.0 / 360)
                .stroke(LinearGradient(colors: [.clear, PublicColor.white.opacity(variant.isSealed ? 0.5 : 0.8), .clear],
                                       startPoint: UnitPoint(x: gradientEdge, y: 0.5), endPoint: UnitPoint(x: 0.5, y: gradientEdge)),
                        style: StrokeStyle(lineWidth: large ? 1.5 : 1, lineCap: .round))
                .padding(inset)
            if large {
                let scale = diameter / 60
                let offset = tilt.specularOffset(scale: scale)
                Ellipse().fill(PublicColor.white.opacity(variant.isSealed ? 0.55 : 0.85))
                    .frame(width: 7 * scale, height: 2.5 * scale)
                    .rotationEffect(.degrees(-45))
                    .position(x: diameter * 0.29 + offset.width, y: diameter * 0.24 + offset.height)
            }
        }
    }
}
