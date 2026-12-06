import SwiftUI

/// PROBE-REMOVE: throwaway frame-cost probe. `HEAD_AUTOPLAY=1` cycles the drawer by itself; `HEAD_SKIP=veil,frost`
/// leaves those layers out; `HEAD_METER=1` prints how many frames ran late each second, so a run can price each layer.
nonisolated enum HeadProbe {
    nonisolated static let skip = Set((ProcessInfo.processInfo.environment["HEAD_SKIP"] ?? "").split(separator: ",").map(String.init))
    nonisolated static let meters = ProcessInfo.processInfo.environment["HEAD_METER"] != nil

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
