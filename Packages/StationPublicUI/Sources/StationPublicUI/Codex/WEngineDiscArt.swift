import StationCore
import StationDesignKit
import SwiftUI

struct WEngineDiscArt: View {
    let engine: CatalogWEngine?
    let fallback: URL?
    let name: String

    var ringSize: CGFloat = 176
    private var artSize: CGFloat { ringSize * 10 / 11 }

    enum Source: Hashable {
        case disc(Int), icon(URL?)
    }

    var source: Source { engine.map { .disc($0.id) } ?? .icon(fallback) }
    var itemIcon: URL? { fallback ?? engine?.icon }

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
            WEnginePlayback(engine: engine, fallback: itemIcon, name: name, artSize: artSize)
                .id(source)
                .transition(.identity)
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
    @Environment(\.gradeLightVisible) private var onShownPage
    @State private var frame = Frame.loading
    @State private var visible = true

    private static let artwork = CodexArtwork()

    private enum Frame {
        case loading, disc(CGImage), icon(CGImage), initials

        var isDisc: Bool {
            if case .disc = self { true } else { false }
        }
    }

    var body: some View {
        let animated = !reduceMotion && playAnimatedImages && onShownPage
        let active = visible && scenePhase == .active
        let pixels = Int((artSize * displayScale).rounded(.up))
        ZStack {
            switch engine == nil && fallback == nil ? .initials : frame {
            case .disc(let image), .icon(let image):
                Image(decorative: image, scale: displayScale)
                    .resizable().interpolation(.high).scaledToFill()
                    .scaleEffect(frame.isDisc ? 1 : 1.04)
                    .transition(.opacity)
            case .initials:
                Text(EndgameArt.initials(of: name)).publicText(PublicType.rowTitle)
            case .loading:
                Circle().strokeBorder(PublicColor.figureDim.opacity(0.15), lineWidth: artSize * 0.095)
                    .padding(artSize * 0.07)
                Circle().strokeBorder(PublicColor.figureDim.opacity(0.18), lineWidth: 1)
                    .padding(artSize * 0.20)
                PublicLoadingIndicator("Loading W-Engine")
            }
        }
        .animation(reduceMotion ? nil : PublicMotion.unfold, value: frame.isDisc)
        .onScrollVisibilityChange(threshold: 0.01) { visible = $0 }
        .task(id: Playback(pixels: pixels, animated: animated, active: active)) {
            // A hidden drawer page loads one frame, so paging to it skips the loading ring, then holds what it has.
            guard active, pixels > 0, onShownPage || !frame.isDisc, !Task.isCancelled else { return }
            if engine != nil && !frame.isDisc { frame = .loading }
            if let engine, let asset = try? await Self.artwork.wEngineDisc(for: engine), !Task.isCancelled {
                await PublicAnimatedFrames.play(bytes: asset.bytes, maxPixels: pixels, animated: animated,
                                                firstFrameCrop: WEngineDiscCrop.rect) { image in
                    if !Task.isCancelled { frame = .disc(image) }
                }
            }
            guard !Task.isCancelled, !frame.isDisc else { return }
            if let fallback {
                let size = CGSize(width: artSize, height: artSize)
                let limit = PublicImageCache.bucketedPixelSize(size, scale: displayScale)
                let icon = await PublicImageCache.shared.image(for: fallback, maxPixelSize: limit)
                guard !Task.isCancelled else { return }
                if let icon {
                    frame = .icon(icon)
                    return
                }
            }
            frame = .initials
        }
    }

    private struct Playback: Hashable {
        let pixels: Int
        let animated: Bool
        let active: Bool
    }
}
