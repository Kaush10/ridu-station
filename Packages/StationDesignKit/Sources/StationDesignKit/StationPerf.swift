import Foundation
import os

nonisolated public enum StationPerf {
    private static let signposter: OSSignposter? = UserDefaults.standard.bool(forKey: "StationPerf")
        ? OSSignposter(subsystem: "com.kaush.ridustation", category: .pointsOfInterest)
        : nil

    public struct SurfaceCacheCounts: Equatable, Sendable {
        public internal(set) var hits = 0
        public internal(set) var misses = 0
        public internal(set) var oversizedFallbacks = 0
    }

    @MainActor public static var surfaceCacheCounts: SurfaceCacheCounts { PublicSurfaceRasterCache.shared.counts }

    static var isEnabled: Bool { signposter != nil }

    public struct Interval {
        fileprivate let signposter: OSSignposter
        fileprivate let name: StaticString
        fileprivate let state: OSSignpostIntervalState

        public func end() {
            signposter.endInterval(name, state)
        }
    }

    public static func begin(_ name: StaticString) -> Interval? {
        guard let signposter, signposter.isEnabled else { return nil }
        return Interval(signposter: signposter, name: name,
                        state: signposter.beginInterval(name, id: signposter.makeSignpostID()))
    }

    public static func withInterval<Value>(_ name: StaticString, _ work: () throws -> Value) rethrows -> Value {
        let interval = begin(name)
        defer { interval?.end() }
        return try work()
    }
}
