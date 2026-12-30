import StationCore
import StationDesignKit
import SwiftUI

struct WEngineDiscArt: View {
    let engine: CatalogWEngine?
    let fallback: URL?
    let name: String

    var ringSize: CGFloat = 176
    var artwork = Self.artwork
    private static let artwork = CodexArtwork()
    private var artSize: CGFloat { ringSize * 10 / 11 }

    enum Source: Hashable {
        case disc(Int), icon(URL?)
    }

    enum Frame {
        case loading, disc(CGImage), icon(URL, CGImage), initials(URL?)

        var isDisc: Bool {
            if case .disc = self { true } else { false }
        }

        func displayed(for url: URL?) -> Self {
            switch self {
            case .icon(let loaded, _) where loaded != url: .loading
            case .initials(let failed) where failed != url: .loading
            default: self
            }
        }

        mutating func received(_ image: CGImage?, for url: URL) {
            if let image {
                self = .icon(url, image)
            } else if case .icon(let loaded, _) = self, loaded == url {
                return
            } else {
                self = .initials(url)
            }
        }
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
            WEnginePlayback(engine: engine, fallback: itemIcon, name: name, artSize: artSize, artwork: artwork)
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
    let artwork: CodexArtwork

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityPlayAnimatedImages) private var playAnimatedImages
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.displayScale) private var displayScale
    @State private var frame = WEngineDiscArt.Frame.loading
    @State private var visible = true

    private struct IconRequest: Equatable {
        let url: URL
        let pixels: Int
    }

    private func iconRequest(active: Bool, pixels: Int) -> IconRequest? {
        guard active, pixels > 0, let fallback else { return nil }
        switch frame {
        case .icon, .initials: return IconRequest(url: fallback, pixels: pixels)
        case .loading, .disc: return nil
        }
    }

    var body: some View {
        let animated = !reduceMotion && playAnimatedImages
        let active = visible && scenePhase == .active
        let pixels = PublicImageCache.bucketedPixelSize(CGSize(width: artSize, height: artSize), scale: displayScale)
        let request = iconRequest(active: active, pixels: pixels)
        ZStack {
            switch engine == nil && fallback == nil ? .initials(nil) : frame.displayed(for: fallback) {
            case .disc(let image), .icon(_, let image):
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
            guard active, pixels > 0, !Task.isCancelled else { return }
            if engine != nil, case .initials = frame { frame = .loading }
            if let engine, let asset = await disc(of: engine), !Task.isCancelled {
                await PublicAnimatedFrames.play(bytes: asset.bytes, maxPixels: pixels, animated: animated,
                                                firstFrameCrop: WEngineDiscCrop.rect) { image in
                    if !Task.isCancelled { frame = .disc(image) }
                }
            }
            if !Task.isCancelled, case .loading = frame { frame = .initials(nil) }
        }
        .task(id: request) {
            guard let request else { return }
            let icon = await PublicArtRecovery.shared.load(request.url) {
                await PublicImageCache.shared.image(for: request.url, maxPixelSize: request.pixels)
            } onFailure: {
                if !frame.isDisc { frame.received(nil, for: request.url) }
            }
            if let icon, !frame.isDisc { frame.received(icon, for: request.url) }
        }
    }

    /// Nil when the engine has no animated disc. The item icon stands in while a failed one is asked for again.
    private func disc(of engine: CatalogWEngine) async -> CodexArtwork.Asset? {
        await PublicArtRecovery.shared.load {
            do {
                return try await artwork.wEngineDisc(for: engine).map { .loaded($0) } ?? .refused
            } catch {
                return CodexArtwork.canStillLoad(after: error) ? .failed() : .refused
            }
        } onFailure: {
            if case .loading = frame { frame = .initials(nil) }
        }
    }

    private struct Playback: Hashable {
        let pixels: Int
        let animated: Bool
        let active: Bool
    }
}
