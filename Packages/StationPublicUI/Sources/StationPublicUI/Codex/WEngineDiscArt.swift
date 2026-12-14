import StationCore
import StationDesignKit
import SwiftUI

struct WEngineDiscArt: View {
    let engine: CatalogWEngine?
    let fallback: URL?
    let name: String

    var ringSize: CGFloat = 176
    private var artSize: CGFloat { ringSize * 10 / 11 }

    var body: some View {
        ZStack {
            Color.clear.publicSurface(PublicSurface(
                shape: .capsule, paints: [.solid(PublicColor.sidebarChamber)],
                shadows: [.inset(0, 2, 6, 0, 0x000000CC), .inset(0, -1, 0, 0, 0xFFFFFF14),
                          .outer(0, 0, 0, 1, 0x000000FF)], glassRole: .well
            ))
            Circle().strokeBorder(PublicColor.amber.opacity(0.2), lineWidth: 1).padding(3)
            PublicSurface(shape: .capsule, paints: [.solid(PublicColor.sidebarChamber)],
                          shadows: [.outer(0, 10, 24, -6, 0x000000E6), .outer(0, 0, 28, -4, 0xFFB40040)])
                .frame(width: artSize, height: artSize)
            WEnginePlayback(engine: engine, fallback: fallback, name: name, artSize: artSize)
                .id(engine?.id)
                .frame(width: artSize, height: artSize)
                .clipShape(Circle())
        }
        .frame(width: ringSize, height: ringSize)
        .accessibilityHidden(true)
    }
}

private struct WEnginePlayback: View {
    let engine: CatalogWEngine?
    let fallback: URL?
    let name: String
    let artSize: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityPlayAnimatedImages) private var playAnimatedImages
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.displayScale) private var displayScale
    @State private var image: CGImage?
    @State private var visible = true

    private static let artwork = CodexArtwork()
    @State private var failed = false

    var body: some View {
        let animated = !reduceMotion && playAnimatedImages
        let active = visible && scenePhase == .active
        let pixels = Int((artSize * displayScale).rounded(.up))
        ZStack {
            if let image {
                Image(decorative: image, scale: displayScale)
                    .resizable().interpolation(.high).scaledToFill()
            } else if engine == nil || failed {
                PublicRemoteImage(fallback) {
                    Text(EndgameArt.initials(of: name)).publicText(PublicType.rowTitle)
                }
                .scaleEffect(1.04)
            } else {
                Circle().strokeBorder(PublicColor.figureDim.opacity(0.15), lineWidth: artSize * 0.095)
                    .padding(artSize * 0.07)
                Circle().strokeBorder(PublicColor.figureDim.opacity(0.18), lineWidth: 1)
                    .padding(artSize * 0.20)
                PublicLoadingIndicator("Loading W-Engine")
            }
        }
        .animation(reduceMotion ? nil : PublicMotion.unfold, value: image != nil)
        .onScrollVisibilityChange(threshold: 0.01) { visible = $0 }
        .task(id: Playback(pixels: pixels, animated: animated, active: active)) {
            guard let engine, active else { return }
            if let asset = try? await Self.artwork.wEngineDisc(for: engine), !Task.isCancelled {
                await PublicAnimatedFrames.play(bytes: asset.bytes, maxPixels: pixels, animated: animated,
                                                firstFrameCrop: WEngineDiscCrop.rect) { frame in
                    if !Task.isCancelled { image = frame }
                }
            }
            if !Task.isCancelled && image == nil { failed = true }
        }
    }

    private struct Playback: Hashable {
        let pixels: Int
        let animated: Bool
        let active: Bool
    }
}
