import OSLog
import SwiftUI

/// PROBE-REMOVE: throwaway frame-cost probe. `HEAD_AUTOPLAY=1` cycles the drawer by itself; `HEAD_SKIP=veil,frost`
/// leaves those layers out; `HEAD_METER=1` prints how many frames ran late each second, so a run can price each layer.
nonisolated enum HeadProbe {
    nonisolated static let skip = Set((ProcessInfo.processInfo.environment["HEAD_SKIP"] ?? "").split(separator: ",").map(String.init))
    nonisolated static let meters = ProcessInfo.processInfo.environment["HEAD_METER"] != nil

    /// `HEAD_REPRO=bounce` (env or `-HEAD_REPRO bounce`) opens the drawer the moment the page starts to coast, and
    /// `bounceclose` closes it then, so two motions overlap on cue.
    nonisolated static let repro = ProcessInfo.processInfo.environment["HEAD_REPRO"] ?? UserDefaults.standard.string(forKey: "HEAD_REPRO")
    nonisolated static let log = Logger(subsystem: "station.head", category: "probe")

    static func skips(_ layer: String) -> Bool { skip.contains(layer) }

    /// Logs each page scroll phase with where the page sits against its rest, and flags a page that comes to rest
    /// off its top.
    @MainActor static func page(_ old: ScrollPhase, _ new: ScrollPhase, _ geometry: ScrollGeometry, velocity: CGVector?,
                                detent: HeadDetent, move: (HeadDetent) -> Void) {
        let rest = -geometry.contentInsets.top, y = geometry.contentOffset.y
        trace("page \(old) -> \(new) y \(y) rest \(rest) height \(geometry.contentSize.height) detent \(detent)")
        if new == .idle, y < rest - 1 { trace("REST-OFF-TOP \(rest - y)") }
        guard new == .decelerating, old == .interacting, (velocity?.dy ?? 0) < 0 else { return }
        if repro == "bounce", detent == .compact { move(.medium) }
    }

    @MainActor static func inset(_ old: CGFloat, _ new: CGFloat) { trace("inset \(old) -> \(new)") }

    /// To the unified log for the simulator and to stdout for a phone attached with `devicectl --console`.
    static func trace(_ line: String) {
        log.notice("HEADTRACE \(line, privacy: .public)")
        print("HEADTRACE \(line)")
    }

    @MainActor static func autoplay(_ move: (HeadDetent) -> Void) async {
        guard ProcessInfo.processInfo.environment["HEAD_AUTOPLAY"] != nil else { return }
        try? await Task.sleep(for: .seconds(2))
        for _ in 0..<4 {
            for target in [HeadDetent.medium, .expanded, .medium, .compact] {
                move(target)
                try? await Task.sleep(for: .seconds(0.9))
            }
        }
        print("HEADMETER done")
    }
}

/// PROBE-REMOVE: ticks every display frame and prints, once a second, the frames that came later than 1.5 refreshes.
struct HeadFrameMeter: View {
    private final class Tally {
        var last: Date?
        var since = Date()
        var frames = 0, late = 0, dropped = 0
        var worst = 0.0

        func tick(_ date: Date) {
            defer { last = date }
            guard let last else { since = date; return }
            let gap = date.timeIntervalSince(last)
            frames += 1
            worst = max(worst, gap)
            if gap > 1.5 / 120 { late += 1; dropped += Int((gap * 120).rounded()) - 1 }
            guard date.timeIntervalSince(since) >= 1 else { return }
            print("HEADMETER frames \(frames) late \(late) dropped \(dropped) worst \(Int(worst * 1000))ms")
            since = date
            frames = 0; late = 0; dropped = 0; worst = 0
        }
    }

    @State private var tally = Tally()

    var body: some View {
        if HeadProbe.meters {
            TimelineView(.animation) { context in
                let _ = tally.tick(context.date)
                Color.clear
            }
            .allowsHitTesting(false)
        }
    }
}
