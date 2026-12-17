import Foundation
import SwiftUI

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

    private static func clamp(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, -maxAngle), maxAngle)
    }
}

@MainActor @Observable final class OLEDScrollState {
    var active = false
}

extension EnvironmentValues {
    @Entry var oledScrollStates: [OLEDScrollState] = []
}

private struct OLEDChromaScrollActivity: ViewModifier {
    @Environment(\.oledScrollStates) private var ancestors
    @State private var scroll = OLEDScrollState()

    func body(content: Content) -> some View {
        content
            .environment(\.oledScrollStates, ancestors + [scroll])
            .onScrollPhaseChange { _, phase in
                let active = phase != .idle
                if scroll.active != active { scroll.active = active }
            }
    }
}

public extension View {
    func pausesOLEDChromaWhileScrolling() -> some View {
        modifier(OLEDChromaScrollActivity())
    }
}
