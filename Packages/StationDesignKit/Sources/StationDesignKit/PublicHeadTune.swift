import SwiftUI

/// Every number and switch that decides how the head feels. The defaults are the head as it shipped; debug builds read
/// `live` from the on-device tuner, release builds read the defaults.
nonisolated struct HeadTune: Codable, Equatable, Sendable {
    enum Slab: String, Codable, CaseIterable, Sendable { case layered, rigid, stretch }
    enum Tap: String, Codable, CaseIterable, Sendable { case soft, solid, rigid, light, medium, heavy }

    var preset = "Current"

    var response = 0.42
    var damping = 0.86
    var endDamping = 1.0

    var rubber: CGFloat = 0.55
    var stretch: CGFloat = 64
    var flick: CGFloat = 500
    var threshold: CGFloat = 56
    var catchStrength: CGFloat = 0
    var catchRadius: CGFloat = 24

    var crossClick = false
    var crossTap = Tap.rigid
    var crossIntensity = 0.7
    var crossGlint = false
    var landTap = Tap.soft
    var landIntensity = 0.6

    var slab = Slab.layered
    var underBar = false
    var fogReach: CGFloat = 0.6
    var fogSpill: CGFloat = 16
    var fogTint: CGFloat = 0.35
    var footFeather: CGFloat = 0

    var swapShare: CGFloat = 0.6
    var steadySwap = false
    var steadyLamp = false
    var flashLength = 0.32

    var dim = 0.35
    var expandedDim = 0.45
    var blur: CGFloat = 4
    var expandedBlur: CGFloat = 6
    var recede: CGFloat = 0

    var spring: Spring { Spring(response: response, dampingRatio: damping) }
    var endSpring: Spring { Spring(response: response, dampingRatio: endDamping) }
    var crossFeedback: SensoryFeedback { Self.feedback(crossTap, crossIntensity) }
    var landFeedback: SensoryFeedback { Self.feedback(landTap, landIntensity) }

    static func feedback(_ tap: Tap, _ intensity: Double) -> SensoryFeedback {
        switch tap {
        case .soft: .impact(flexibility: .soft, intensity: intensity)
        case .solid: .impact(flexibility: .solid, intensity: intensity)
        case .rigid: .impact(flexibility: .rigid, intensity: intensity)
        case .light: .impact(weight: .light, intensity: intensity)
        case .medium: .impact(weight: .medium, intensity: intensity)
        case .heavy: .impact(weight: .heavy, intensity: intensity)
        }
    }

    /// Plays `animation` at the tuner's speed, untouched at full speed.
    static func timed(_ animation: Animation) -> Animation {
        speed == 1 ? animation : animation.speed(speed)
    }

    #if DEBUG
    static var live: HeadTune { HeadTuner.shared.tune }
    static var speed: Double { HeadTuner.shared.speed }
    #else
    static let live = HeadTune()
    static let speed = 1.0
    #endif
}

#if DEBUG
extension HeadTune {
    static let presets: [HeadTune] = [HeadTune(), latch, shutter, elastic]

    /// Quick and exact: a light slab that clicks past each stop and lands without a wobble.
    static let latch = HeadTune(
        preset: "Latch", response: 0.30, damping: 0.88, endDamping: 1.0,
        rubber: 0.45, stretch: 40, flick: 380, threshold: 48, catchStrength: 0.55, catchRadius: 18,
        crossClick: true, crossTap: .rigid, crossIntensity: 0.8, crossGlint: true, landTap: .rigid, landIntensity: 0.5,
        slab: .stretch, underBar: true, fogReach: 0.55, fogSpill: 14, fogTint: 0.35, footFeather: 12,
        swapShare: 0.35, steadySwap: true, steadyLamp: true, flashLength: 0.28,
        dim: 0.35, expandedDim: 0.45, blur: 4, expandedBlur: 6, recede: 0)

    /// Heavy hardware: slow to start, damped, a deep catch at each stop and a thunk on landing.
    static let shutter = HeadTune(
        preset: "Shutter", response: 0.48, damping: 0.96, endDamping: 1.0,
        rubber: 0.32, stretch: 28, flick: 650, threshold: 64, catchStrength: 0.8, catchRadius: 28,
        crossClick: true, crossTap: .heavy, crossIntensity: 0.9, crossGlint: true, landTap: .heavy, landIntensity: 0.7,
        slab: .rigid, underBar: true, fogReach: 0.7, fogSpill: 20, fogTint: 0.5, footFeather: 16,
        swapShare: 0.5, steadySwap: true, steadyLamp: true, flashLength: 0.45,
        dim: 0.45, expandedDim: 0.55, blur: 6, expandedBlur: 9, recede: 0.03)

    /// Loose and alive: long stretch past the ends, overshoot on landing, soft ticks.
    static let elastic = HeadTune(
        preset: "Elastic", response: 0.46, damping: 0.70, endDamping: 0.78,
        rubber: 0.75, stretch: 110, flick: 300, threshold: 44, catchStrength: 0.2, catchRadius: 30,
        crossClick: true, crossTap: .soft, crossIntensity: 0.5, crossGlint: false, landTap: .soft, landIntensity: 0.7,
        slab: .stretch, underBar: true, fogReach: 0.5, fogSpill: 24, fogTint: 0.3, footFeather: 24,
        swapShare: 0.6, steadySwap: true, steadyLamp: true, flashLength: 0.36,
        dim: 0.30, expandedDim: 0.40, blur: 5, expandedBlur: 8, recede: 0.02)

    /// The values as text to paste back into the thread.
    var constants: String {
        func n(_ value: CGFloat) -> String { String(format: "%.2f", Double(value)) }
        func n(_ value: Double) -> String { String(format: "%.2f", value) }
        return """
        HeadTune \(preset)
        spring    response \(n(response))  damping \(n(damping))  endDamping \(n(endDamping))
        drag      rubber \(n(rubber))  stretch \(n(stretch))  flick \(n(flick))  openPull \(n(threshold))
        catch     strength \(n(catchStrength))  radius \(n(catchRadius))
        clicks    cross \(crossClick ? "on" : "off") \(crossTap.rawValue) \(n(crossIntensity))  glint \(crossGlint ? "on" : "off")  land \(landTap.rawValue) \(n(landIntensity))
        slab      \(slab.rawValue)  steadyLamp \(steadyLamp ? "on" : "off")  flash \(n(flashLength))
        underBar  \(underBar ? "on" : "off")  reach \(n(fogReach))  spill \(n(fogSpill))  tint \(n(fogTint))  footFeather \(n(footFeather))
        deepen    swapShare \(n(swapShare))  steadySwap \(steadySwap ? "on" : "off")
        backdrop  dim \(n(dim))/\(n(expandedDim))  blur \(n(blur))/\(n(expandedBlur))  recede \(n(recede))
        """
    }
}

/// The tuner's state, shared by every head on screen and kept across launches.
@Observable nonisolated final class HeadTuner: @unchecked Sendable {
    enum Panel { case closed, mini, open }

    static let shared = HeadTuner()
    private static let key = "station.headTune"

    var tune: HeadTune {
        didSet { save() }
    }
    var speed = 1.0
    var panel = Panel.closed

    private init() {
        let stored = UserDefaults.standard.data(forKey: Self.key)
        tune = stored.flatMap { try? JSONDecoder().decode(HeadTune.self, from: $0) } ?? HeadTune()
    }

    func pick(_ preset: HeadTune) { tune = preset }

    func edit(_ change: (inout HeadTune) -> Void) {
        var next = tune
        change(&next)
        if next != tune, !next.preset.hasSuffix("*") { next.preset += "*" }
        tune = next
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(tune) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
    }
}
#endif
