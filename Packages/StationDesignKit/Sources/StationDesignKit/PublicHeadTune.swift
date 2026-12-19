import SwiftUI
#if DEBUG
import Synchronization
#endif

/// Every number and switch that decides how the head feels. The defaults are Elastic, the chosen feel.
nonisolated struct HeadTune: Codable, Equatable, Sendable {
    enum Slab: String, Codable, CaseIterable, Sendable { case rigid, stretch }

    var preset = "Elastic"

    var response = 0.46
    var damping = 0.70
    var endDamping = 0.78

    var rubber: CGFloat = 0.75
    var stretch: CGFloat = 110
    var flick: CGFloat = 300
    /// Seconds of a flick's speed carried past the release: a hard enough throw skips a stop, opening or closing.
    var throwing: CGFloat = 0.2
    var threshold: CGFloat = 44
    var reach: CGFloat = 44
    var catchStrength: CGFloat = 0.2
    var catchRadius: CGFloat = 30

    var crossGlint = false

    var slab = Slab.stretch
    var band: CGFloat = 72
    var footFeather: CGFloat = 24

    var swapShare: CGFloat = 0.6
    var flashLength = 0.30
    var flashPeak = 0.20

    var dim = 0.30
    var expandedDim = 0.40
    var blur: CGFloat = 5
    var expandedBlur: CGFloat = 8
    var recede: CGFloat = 0.02

    var spring: Spring { Spring(response: response, dampingRatio: damping) }
    var endSpring: Spring { Spring(response: response, dampingRatio: endDamping) }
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
    static let presets: [HeadTune] = [HeadTune(), latch, shutter, shipped]

    /// Quick and exact: a light slab that lights its lamp at each stop and lands without a wobble.
    static let latch = HeadTune(
        preset: "Latch", response: 0.30, damping: 0.88, endDamping: 1.0,
        rubber: 0.45, stretch: 40, flick: 380, threshold: 48, catchStrength: 0.55, catchRadius: 18,
        crossGlint: true, footFeather: 12, swapShare: 0.35, flashLength: 0.28,
        dim: 0.35, expandedDim: 0.45, blur: 4, expandedBlur: 6, recede: 0)

    /// The spring and drag the head shipped with, under the same frost, swap and lamp.
    static let shipped = HeadTune(
        preset: "Shipped", response: 0.42, damping: 0.86, endDamping: 1.0,
        rubber: 0.55, stretch: 64, flick: 500, threshold: 56, catchStrength: 0, catchRadius: 24,
        crossGlint: false, swapShare: 0.6, flashLength: 0.32)

    /// Heavy hardware: slow to start, damped, a deep catch at each stop.
    static let shutter = HeadTune(
        preset: "Shutter", response: 0.48, damping: 0.96, endDamping: 1.0,
        rubber: 0.32, stretch: 28, flick: 650, threshold: 64, catchStrength: 0.8, catchRadius: 28,
        crossGlint: true, slab: .rigid, footFeather: 16,
        swapShare: 0.5, flashLength: 0.45,
        dim: 0.45, expandedDim: 0.55, blur: 6, expandedBlur: 9, recede: 0.03)

    /// The values as text to paste back into the thread.
    var constants: String {
        func n(_ value: CGFloat) -> String { String(format: "%.2f", Double(value)) }
        func n(_ value: Double) -> String { String(format: "%.2f", value) }
        return """
        HeadTune \(preset)
        spring    response \(n(response))  damping \(n(damping))  endDamping \(n(endDamping))
        drag      rubber \(n(rubber))  stretch \(n(stretch))  flick \(n(flick))  throw \(n(throwing))  openPull \(n(threshold))  reach \(n(reach))
        catch     strength \(n(catchStrength))  radius \(n(catchRadius))
        cross     glint \(crossGlint ? "on" : "off")
        slab      \(slab.rawValue)  flash \(n(flashLength))  flashPeak \(n(flashPeak))
        frost     band \(n(band))  footFeather \(n(footFeather))
        deepen    swapShare \(n(swapShare))
        backdrop  dim \(n(dim))/\(n(expandedDim))  blur \(n(blur))/\(n(expandedBlur))  recede \(n(recede))
        """
    }
}

@Observable nonisolated final class HeadTuner: Sendable {
    enum Panel: Hashable, Sendable { case closed, mini, open }

    private struct State: Sendable {
        var tune: HeadTune
        var speed: Double
        var panel: Panel
    }

    static let shared = HeadTuner(storageKey: HeadTuner.key)
    private static let key = "station.headTune.v9"

    @ObservationIgnored private let storageKey: String?
    @ObservationIgnored private let state: Mutex<State>

    var tune: HeadTune {
        get {
            access(keyPath: \.tune)
            return state.withLock { $0.tune }
        }
        set {
            withMutation(keyPath: \.tune) {
                state.withLock { current in
                    current.tune = newValue
                    Self.save(newValue, forKey: storageKey)
                }
            }
        }
    }

    var speed: Double {
        get {
            access(keyPath: \.speed)
            return state.withLock { $0.speed }
        }
        set {
            withMutation(keyPath: \.speed) {
                state.withLock { $0.speed = newValue }
            }
        }
    }

    var panel: Panel {
        get {
            access(keyPath: \.panel)
            return state.withLock { $0.panel }
        }
        set {
            withMutation(keyPath: \.panel) {
                state.withLock { $0.panel = newValue }
            }
        }
    }

    init(storageKey: String? = HeadTuner.key) {
        self.storageKey = storageKey
        let stored = storageKey.flatMap { UserDefaults.standard.data(forKey: $0) }
        let initial = stored.flatMap { try? JSONDecoder().decode(HeadTune.self, from: $0) } ?? HeadTune()
        state = Mutex(State(tune: initial, speed: 1.0, panel: .closed))
    }

    func pick(_ preset: HeadTune) { tune = preset }

    func edit(_ change: (inout HeadTune) -> Void) {
        withMutation(keyPath: \.tune) {
            state.withLock { current in
                var next = current.tune
                change(&next)
                if next != current.tune, !next.preset.hasSuffix("*") { next.preset += "*" }
                current.tune = next
                Self.save(next, forKey: storageKey)
            }
        }
    }

    private static func save(_ tune: HeadTune, forKey key: String?) {
        guard let key, let data = try? JSONEncoder().encode(tune) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
#endif
