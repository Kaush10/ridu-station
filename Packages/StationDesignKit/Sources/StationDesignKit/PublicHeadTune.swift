import SwiftUI

/// Every number and switch that decides how the head feels. The defaults are Elastic, the chosen feel; debug builds read
/// `live` from the on-device tuner, release builds read the defaults.
nonisolated struct HeadTune: Codable, Equatable, Sendable {
    enum Slab: String, Codable, CaseIterable, Sendable { case rigid, stretch }
    enum Tap: String, Codable, CaseIterable, Sendable { case soft, solid, rigid, light, medium, heavy }

    var preset = "Elastic"

    var response = 0.46
    var damping = 0.70
    var endDamping = 0.78

    var rubber: CGFloat = 0.75
    var stretch: CGFloat = 110
    var flick: CGFloat = 300
    var threshold: CGFloat = 44
    var catchStrength: CGFloat = 0.2
    var catchRadius: CGFloat = 30

    var crossClick = true
    var crossTap = Tap.soft
    var crossIntensity = 0.5
    var crossGlint = false
    var landTap = Tap.soft
    var landIntensity = 0.7

    var slab = Slab.stretch
    var band: CGFloat = PublicHeadGeometry.lipRow
    var fogReach: CGFloat = 0.85
    var footFeather: CGFloat = 24

    var swapShare: CGFloat = 0.6
    var flashLength = 0.36
    var flashPeak = 0.5

    var dim = 0.30
    var expandedDim = 0.40
    var blur: CGFloat = 5
    var expandedBlur: CGFloat = 8
    var recede: CGFloat = 0.02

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
    /// Elastic (the defaults) first, then the candidates it was chosen over.
    static let presets: [HeadTune] = [HeadTune(), latch, shutter, shipped]

    /// Quick and exact: a light slab that clicks past each stop and lands without a wobble.
    static let latch = HeadTune(
        preset: "Latch", response: 0.30, damping: 0.88, endDamping: 1.0,
        rubber: 0.45, stretch: 40, flick: 380, threshold: 48, catchStrength: 0.55, catchRadius: 18,
        crossClick: true, crossTap: .rigid, crossIntensity: 0.8, crossGlint: true, landTap: .rigid, landIntensity: 0.5,
        fogReach: 0.9, footFeather: 12, swapShare: 0.35, flashLength: 0.28,
        dim: 0.35, expandedDim: 0.45, blur: 4, expandedBlur: 6, recede: 0)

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
        slab: .rigid, fogReach: 1.0, footFeather: 16,
        swapShare: 0.5, flashLength: 0.45,
        dim: 0.45, expandedDim: 0.55, blur: 6, expandedBlur: 9, recede: 0.03)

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
        frost     band \(n(band))  reach \(n(fogReach))  footFeather \(n(footFeather))
        deepen    swapShare \(n(swapShare))
        backdrop  dim \(n(dim))/\(n(expandedDim))  blur \(n(blur))/\(n(expandedBlur))  recede \(n(recede))
        """
    }
}

/// The tuner's state, shared by every head on screen and kept across launches.
@Observable nonisolated final class HeadTuner: @unchecked Sendable {
    enum Panel { case closed, mini, open }

    static let shared = HeadTuner()
    private static let key = "station.headTune.v5"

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
