import Foundation
#if os(iOS)
import AVFAudio
import UIKit
#endif

/// One cue per deliberate action. Call from the completion, never from a view update or sync.
nonisolated enum StationSound: String, CaseIterable, Sendable {
    case latch, receipt, pass, resolve, softError

    static let enabledKey = "station.soundEffects"
    static let enabledByDefault = true

    static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: enabledKey) as? Bool ?? enabledByDefault
    }

    var url: URL? {
        Bundle.module.url(forResource: rawValue, withExtension: "wav", subdirectory: "Bundled/Sounds")
    }

    @MainActor static func play(_ cue: Self?) {
        #if os(iOS)
        guard let cue, !Task.isCancelled, UIApplication.shared.applicationState == .active,
              isEnabled() else { return }
        Task { await Player.shared.play(cue) }
        #endif
    }

    #if os(iOS)
    /// Keep file access and audio session setup off the main actor. Drop overlapping cues.
    private actor Player {
        static let shared = Player()
        private var current: AVAudioPlayer?

        func play(_ cue: StationSound) {
            guard current?.isPlaying != true,
                  let url = cue.url else { return }
            let session = AVAudioSession.sharedInstance()
            guard !session.isOtherAudioPlaying, !session.secondaryAudioShouldBeSilencedHint else { return }
            do {
                // Ambient honors the Ring/Silent switch and mixes without interrupting or ducking.
                if session.category != .ambient { try session.setCategory(.ambient) }
                let player = try AVAudioPlayer(contentsOf: url)
                player.volume = 0.35
                if player.play() { current = player }
            } catch {
                // Audio is optional. The visual result and haptic stand on their own.
            }
        }
    }
    #endif
}
