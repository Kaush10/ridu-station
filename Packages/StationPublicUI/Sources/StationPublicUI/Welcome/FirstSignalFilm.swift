#if os(iOS)
import AVFoundation
import StationDesignKit
import SwiftUI
import UIKit

enum FirstSignalAssets {
    nonisolated static let movie = Bundle.module.url(forResource: "FirstSignal", withExtension: "mp4", subdirectory: "Bundled/Welcome")
    static let poster = image("Poster.jpg")
    static let glass = image("Glass.png")

    private static func image(_ name: String) -> UIImage? {
        guard let path = Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Bundled/Welcome") else {
            return nil
        }
        return UIImage(contentsOfFile: path.path)
    }
}

struct FirstSignalFilm: View {
    let covered: Bool
    @Environment(\.scenePhase) private var scene
    @Environment(\.publicLaunchCovered) private var hatch
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var playback = Playback.playing

    private enum Playback {
        case playing, paused, ended

        var action: String {
            switch self {
            case .playing: "Pause preview"
            case .paused: "Resume preview"
            case .ended: "Replay preview"
            }
        }
    }

    var body: some View {
        ZStack {
            if let poster = FirstSignalAssets.poster {
                Color.clear.overlay { Image(uiImage: poster).resizable().scaledToFill() }.clipped()
            }
            if let movie = FirstSignalAssets.movie, !reduced && !lowPower {
                FilmSurface(movie: movie, playing: playback == .playing && scene == .active && !hatch && !covered) {
                    playback = .ended
                }
                .accessibilityHidden(true)
                Button {
                    playback = playback == .playing ? .paused : .playing
                } label: {
                    Color.clear.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(playback.action)
                .accessibilityIdentifier("welcome.film")
            }
            if let glass = FirstSignalAssets.glass {
                Image(uiImage: glass).resizable().allowsHitTesting(false)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }
}

private struct FilmSurface: UIViewRepresentable {
    let movie: URL
    let playing: Bool
    let ended: () -> Void

    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        private var video: AVPlayerLayer { layer as! AVPlayerLayer }
        private var wantsPlayback = false
        private var finished = false
        private var ended: (() -> Void)?

        func prepare(movie: URL, ended: @escaping () -> Void) {
            self.ended = ended
            let item = AVPlayerItem(url: movie)
            let player = AVPlayer(playerItem: item)
            player.isMuted = true
            player.actionAtItemEnd = .pause
            player.preventsDisplaySleepDuringVideoPlayback = false
            video.videoGravity = .resizeAspectFill
            video.player = player
            NotificationCenter.default.addObserver(self, selector: #selector(didFinish),
                                                   name: AVPlayerItem.didPlayToEndTimeNotification, object: item)
        }

        @objc nonisolated private func didFinish() {
            Task { @MainActor [weak self] in
                guard let self, video.player != nil else { return }
                finished = true
                wantsPlayback = false
                ended?()
            }
        }

        func setPlaying(_ playing: Bool) {
            guard playing != wantsPlayback, let player = video.player else { return }
            wantsPlayback = playing
            if playing {
                if finished {
                    finished = false
                    player.seek(to: .zero)
                }
                player.play()
            } else {
                player.pause()
            }
        }

        func stop() {
            NotificationCenter.default.removeObserver(self)
            video.player?.pause()
            video.player = nil
            ended = nil
        }
    }

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.prepare(movie: movie, ended: ended)
        return view
    }

    func updateUIView(_ view: Surface, context: Context) { view.setPlaying(playing) }
    static func dismantleUIView(_ view: Surface, coordinator: ()) { view.stop() }
}
#endif
