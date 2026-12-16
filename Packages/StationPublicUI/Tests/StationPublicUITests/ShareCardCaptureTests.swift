import Foundation
import Testing
@testable import StationPublicUI

/// Writes every card in every skin as an export-size PNG, to hold against the approved boards. It only runs when
/// both folders are given:
/// `TEST_RUNNER_SHARE_CARD_ART=<pictures> TEST_RUNNER_SHARE_CARD_OUT=<folder> xcodebuild test …`
private nonisolated let artFolder = ProcessInfo.processInfo.environment["SHARE_CARD_ART"]
private nonisolated let outFolder = ProcessInfo.processInfo.environment["SHARE_CARD_OUT"]

@Suite(.enabled(if: artFolder != nil && outFolder != nil))
struct ShareCardCaptureTests {
    @Test(arguments: ShareCardSkin.allCases)
    func everyCard(in skin: ShareCardSkin) async throws {
        let loader = ShareCardSamples.loader(try #require(artFolder)), out = URL(filePath: try #require(outFolder))
        let sheets: [(String, ShareCardSheet)] = [
            ("A1", .agent(ShareCardSamples.agent(), skin: skin, orientation: .portrait)),
            ("A2", .agent(ShareCardSamples.agent(), skin: skin, orientation: .landscape)),
            ("A2b", .agent(ShareCardSamples.agent(graded: false), skin: skin, orientation: .landscape)),
            ("A1b", .agent(ShareCardSamples.agent(graded: false), skin: skin, orientation: .portrait)),
            ("E1", .endgame(ShareCardSamples.assault, skin: skin)),
            ("E2", .endgame(ShareCardSamples.shiyu, skin: skin)),
        ]
        for (name, sheet) in sheets {
            let clock = ContinuousClock(), start = clock.now
            let pulse = MainActorPulse()
            let data = try await ShareCardRenderer.png(sheet, loading: loader)
            print("capture \(name) \(skin.rawValue) \(data.count / 1024) KB in \(clock.now - start), \(pulse.stop())")
            try data.write(to: out.appending(path: "\(name)-\(skin.rawValue).png"))
        }
    }
}

/// Ticks on the main actor every millisecond; a long gap between ticks is how long the screen was held.
private final class MainActorPulse {
    private var gaps: [Duration] = []
    private var ticking: Task<Void, Never>?

    init() {
        ticking = Task { [weak self] in
            let clock = ContinuousClock()
            var last = clock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(1))
                self?.gaps.append(clock.now - last)
                last = clock.now
            }
        }
    }

    func stop() -> String {
        ticking?.cancel()
        let held = gaps.sorted().suffix(20).map { Int(($0 / .milliseconds(1)).rounded()) }
        return "main actor held at most \(held.last ?? 0) ms, then \(Array(held.dropLast().reversed()))"
    }
}
