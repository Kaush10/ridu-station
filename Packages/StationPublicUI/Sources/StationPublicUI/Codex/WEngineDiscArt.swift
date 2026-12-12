import StationCore
import StationDesignKit
import SwiftUI

struct WEngineDiscArt: View {
    let engine: CatalogWEngine?
    let fallback: URL?
    let name: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityPlayAnimatedImages) private var playAnimatedImages
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.displayScale) private var displayScale
    @State private var frames: PublicAnimatedFrames?
    @State private var start = Date()

    private let ringSize: CGFloat = 176
    private let artSize: CGFloat = 160
    private let cropScale: CGFloat = 1.04

    var body: some View {
        let animated = !reduceMotion && playAnimatedImages
        ZStack {
            Circle().fill(.clear).publicSurface(CodexSheetStyle.flat(PublicColor.sidebarChamber, shape: .capsule))
            Circle().strokeBorder(PublicColor.amber.opacity(0.25), lineWidth: 1).padding(3)
            Circle().strokeBorder(PublicColor.hairline, lineWidth: 1).padding(8)

            disc(animated: animated)
                .frame(width: artSize, height: artSize)
                .scaleEffect(cropScale)
                .clipShape(Circle())
        }
        .frame(width: ringSize, height: ringSize)
        .accessibilityHidden(true)
        .task(id: Load(engine: engine?.id, animated: animated)) {
            frames = nil
            guard let engine else { return }
            let maxPixels = Int((artSize * cropScale * displayScale).rounded(.up))
            let result = await Self.load(engine, maxPixels: maxPixels, animated: animated)
            if !Task.isCancelled {
                start = Date()
                frames = result
            }
        }
    }

    @ViewBuilder
    private func disc(animated: Bool) -> some View {
        if let frames {
            if animated, scenePhase == .active, frames.isAnimated {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                    artwork(frames.image(at: context.date.timeIntervalSince(start)))
                }
                .onAppear { start = Date() }
            } else {
                artwork(frames.first)
            }
        } else {
            PublicRemoteImage(fallback) {
                Text(EndgameArt.initials(of: name)).publicText(PublicType.rowTitle)
            }
        }
    }

    private func artwork(_ image: CGImage) -> some View {
        Image(decorative: image, scale: displayScale)
            .resizable()
            .interpolation(.high)
            .scaledToFill()
    }

    @concurrent
    private static func load(_ engine: CatalogWEngine, maxPixels: Int, animated: Bool) async -> PublicAnimatedFrames? {
        guard let asset = try? await CodexArtwork().wEngineArt(for: engine, animated: true) else { return nil }
        return PublicAnimatedFrames(bytes: asset.bytes, maxPixels: maxPixels, animated: animated)
    }

    private struct Load: Hashable {
        let engine: Int?
        let animated: Bool
    }
}
