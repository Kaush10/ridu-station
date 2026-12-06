import SwiftUI

/// Every number and switch that decides how the head feels. The defaults are Latch, the lead candidate; debug builds read
/// `live` from the on-device tuner, release builds read the defaults.
nonisolated struct HeadTune: Codable, Equatable, Sendable {
    enum Slab: String, Codable, CaseIterable, Sendable { case rigid, stretch }
    enum Tap: String, Codable, CaseIterable, Sendable { case soft, solid, rigid, light, medium, heavy }

    var preset = "Latch"

    var response = 0.30
    var damping = 0.88
    var endDamping = 1.0

    var rubber: CGFloat = 0.45
    var stretch: CGFloat = 40
    var flick: CGFloat = 380
    var threshold: CGFloat = 48
    var catchStrength: CGFloat = 0.55
    var catchRadius: CGFloat = 18

    var crossClick = true
    var crossTap = Tap.rigid
    var crossIntensity = 0.8
    var crossGlint = true
    var landTap = Tap.rigid
    var landIntensity = 0.5

    var slab = Slab.stretch
    var fogReach: CGFloat = 0.9
    var fogSpill: CGFloat = 36
    var fogTint: CGFloat = 0.5
    var footFeather: CGFloat = 12

    var swapShare: CGFloat = 0.35
    var flashLength = 0.28
    var flashPeak = 0.5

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
nonisolated extension HeadTune {
    /// Latch (the defaults): quick and exact, a light slab that clicks past each stop and lands without a wobble.
    static let presets: [HeadTune] = [HeadTune(), shutter, elastic, shipped]

    /// The spring and drag the head shipped with, under the same frost, swap and lamp.
    static let shipped = HeadTune(
        preset: "Shipped", response: 0.42, damping: 0.86, endDamping: 1.0,
        rubber: 0.55, stretch: 64, flick: 500, threshold: 56, catchStrength: 0, catchRadius: 24,
        crossClick: false, crossTap: .rigid, crossIntensity: 0.7, crossGlint: false, landTap: .soft, landIntensity: 0.6,
        swapShare: 0.6, flashLength: 0.32)

    /// Heavy hardware: slow to start, damped, a deep catch at each stop and a thunk on landing.
    static let shutter = HeadTune(
        preset: "Shutter", response: 0.48, damping: 0.96, endDamping: 1.0,
        rubber: 0.32, stretch: 28, flick: 650, threshold: 64, catchStrength: 0.8, catchRadius: 28,
        crossClick: true, crossTap: .heavy, crossIntensity: 0.9, crossGlint: true, landTap: .heavy, landIntensity: 0.7,
        slab: .rigid, fogReach: 1.0, fogSpill: 44, fogTint: 0.6, footFeather: 16,
        swapShare: 0.5, flashLength: 0.45,
        dim: 0.45, expandedDim: 0.55, blur: 6, expandedBlur: 9, recede: 0.03)

    /// Loose and alive: long stretch past the ends, overshoot on landing, soft ticks.
    static let elastic = HeadTune(
        preset: "Elastic", response: 0.46, damping: 0.70, endDamping: 0.78,
        rubber: 0.75, stretch: 110, flick: 300, threshold: 44, catchStrength: 0.2, catchRadius: 30,
        crossClick: true, crossTap: .soft, crossIntensity: 0.5, crossGlint: false, landTap: .soft, landIntensity: 0.7,
        slab: .stretch, fogReach: 0.85, fogSpill: 40, fogTint: 0.45, footFeather: 24,
        swapShare: 0.6, flashLength: 0.36,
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
        slab      \(slab.rawValue)  flash \(n(flashLength))  flashPeak \(n(flashPeak))
        frost     reach \(n(fogReach))  spill \(n(fogSpill))  tint \(n(fogTint))  footFeather \(n(footFeather))
        deepen    swapShare \(n(swapShare))
        backdrop  dim \(n(dim))/\(n(expandedDim))  blur \(n(blur))/\(n(expandedBlur))  recede \(n(recede))
        """
    }
}

/// The tuner's state, shared by every head on screen and kept across launches.
@Observable nonisolated final class HeadTuner: @unchecked Sendable {
    enum Panel { case closed, mini, open }

    static let shared = HeadTuner()
    private static let key = "station.headTune.v4"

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
