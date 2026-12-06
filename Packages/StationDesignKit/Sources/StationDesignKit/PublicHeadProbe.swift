import Foundation

/// PROBE-REMOVE: throwaway frame-cost probe. `HEAD_AUTOPLAY=1` cycles the drawer by itself; `HEAD_SKIP=veil,frost`
/// leaves those layers out, so a trace can price each one.
nonisolated enum HeadProbe {
    nonisolated static let skip = Set((ProcessInfo.processInfo.environment["HEAD_SKIP"] ?? "").split(separator: ",").map(String.init))

    static func skips(_ layer: String) -> Bool { skip.contains(layer) }

    @MainActor static func autoplay(_ move: (HeadDetent) -> Void) async {
        guard ProcessInfo.processInfo.environment["HEAD_AUTOPLAY"] != nil else { return }
        try? await Task.sleep(for: .seconds(2))
        for _ in 0..<4 {
            for target in [HeadDetent.medium, .expanded, .medium, .compact] {
                move(target)
                try? await Task.sleep(for: .seconds(0.9))
            }
        }
    }
}
