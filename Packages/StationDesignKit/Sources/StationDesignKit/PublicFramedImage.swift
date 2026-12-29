import CoreGraphics
import SwiftUI

nonisolated enum FramedImageGeometry {
    static func canvas(_ frame: CGSize, scale: CGFloat) -> PublicPixelSize? {
        guard frame.isDrawableSize, scale.isFinite, scale > 0 else { return nil }
        return PublicPixelSize(frame, scale: scale)
    }

    static func placement(_ rect: CGRect?, scale: CGFloat = 1) -> CGRect? {
        guard let rect, rect.isDrawableRect, scale.isFinite, scale > 0 else { return nil }
        if scale == 1 { return rect }
        let pixels = CGRect(x: rect.minX * scale, y: rect.minY * scale,
                            width: rect.width * scale, height: rect.height * scale)
        return pixels.isDrawableRect ? pixels : nil
    }
}

/// Remote art drawn at the rect `place` returns for the image's pixel size and the frame's point size.
/// At rest the frame shows one bitmap of its own size, drawn off the main actor by `PublicImageCache`.
/// While `live`, it draws the decoded source at the current rect instead, for a frame that changes on every animation step.
/// Both draw at the frame's size in this pass, and a source or crop already in memory shows in this pass too, so a frame
/// that appears mid-animation is never blank or a step behind. Until a resting frame's own crop is ready it draws the
/// source live when it has it; a crop made for another rule shows only while nothing better is in memory.
/// A `fade` is baked into the rest bitmap; a live frame draws without it.
public struct PublicFramedImage<Placeholder: View>: View {
    public typealias Place = @Sendable (_ image: CGSize, _ frame: CGSize) -> CGRect?

    private struct LoadKey: Equatable {
        let url: URL?
        let canvas: PublicPixelSize?
        let framing: String
        let fade: PublicEdgeFade?
        let live: Bool
    }

    private static var liveMaxPixelSize: Int { 1536 }

    let url: URL?
    let framing: String
    let live: Bool
    let fade: PublicEdgeFade?
    let knownSize: CGSize?
    let place: Place
    private let placeholder: Placeholder
    @Environment(\.displayScale) private var displayScale
    @State private var size = CGSize.zero
    @State private var failed: LoadKey?
    @State private var framed: (url: URL, framing: String, image: CGImage)?
    @State private var source: (url: URL, image: CGImage)?

    /// `framing` names the placement rule. Two rules at one frame size must use different names.
    public init(_ url: URL?, framing: String, live: Bool = false, fade: PublicEdgeFade? = nil,
                knownSize: CGSize? = nil, place: @escaping Place, @ViewBuilder placeholder: () -> Placeholder) {
        self.url = url
        self.framing = framing
        self.live = live
        self.fade = fade
        self.knownSize = knownSize
        self.place = place
        self.placeholder = placeholder()
    }

    public var body: some View {
        if let knownSize {
            let drawable = knownSize.isDrawableSize && displayScale.isFinite && displayScale > 0
            let canvas = drawable ? FramedImageGeometry.canvas(knownSize, scale: displayScale) : nil
            let rest = drawable && !live ? restImage(knownSize) : nil
            let liveSource = drawable && rest == nil ? liveImage : nil
            let needsLoad = url != nil && drawable && (live ? (liveSource == nil) : (rest == nil))
            let request = needsLoad
                ? LoadKey(url: url, canvas: canvas, framing: framing, fade: fade, live: live)
                : LoadKey(url: nil, canvas: nil, framing: "", fade: nil, live: false)
            rendered(frame: knownSize, drawable: drawable, rest: rest, liveSource: liveSource, request: request)
                .frame(width: knownSize.width, height: knownSize.height)
                .task(id: request) {
                    await load(request, frameSize: knownSize)
                }
                .clipped()
                .accessibilityHidden(true)
        } else {
            let canvas = FramedImageGeometry.canvas(size, scale: displayScale)
            let request = LoadKey(url: url, canvas: canvas, framing: framing, fade: fade, live: live)
            GeometryReader { proxy in
                let frame = proxy.size
                let drawable = frame.isDrawableSize && displayScale.isFinite && displayScale > 0
                let rest = drawable && !live ? restImage(frame) : nil
                let liveSource = drawable && rest == nil ? liveImage : nil
                rendered(frame: frame, drawable: drawable, rest: rest, liveSource: liveSource, request: request)
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .task(id: request) {
                await load(request, frameSize: size)
            }
            .clipped()
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private func rendered(frame: CGSize, drawable: Bool, rest: CGImage?, liveSource: CGImage?, request: LoadKey) -> some View {
        if !drawable {
            placeholder
        } else if let liveSource,
                  let rect = FramedImageGeometry.placement(place(CGSize(width: liveSource.width, height: liveSource.height), frame)) {
            Image(decorative: liveSource, scale: displayScale).resizable()
                .frame(width: rect.width, height: rect.height)
                .offset(x: rect.minX, y: rect.minY)
        } else if let rest = rest ?? (framed?.url == url ? framed?.image : nil) {
            Image(decorative: rest, scale: displayScale).resizable()
                .frame(width: frame.width, height: frame.height)
                .transition(PublicReveal())
        } else if url != nil && failed != request {
            PublicArtworkSkeleton().transition(.identity)
        } else {
            placeholder
                .frame(width: frame.width, height: frame.height)
                .transition(.identity)
        }
    }

    private func restImage(_ frame: CGSize) -> CGImage? {
        guard let url else { return nil }
        let canvas = FramedImageGeometry.canvas(frame, scale: displayScale)
        if let canvas, let cached = PublicImageCache.shared.cachedFramedImage(for: url, canvas: canvas, framing: framing,
                                                                              fade: fade) {
            return cached
        }
        return framed?.url == url && framed?.framing == framing ? framed?.image : nil
    }

    private var liveImage: CGImage? {
        guard let url else { return nil }
        if let source, source.url == url { return source.image }
        return PublicImageCache.shared.cachedImage(for: url, maxPixelSize: Self.liveMaxPixelSize)
    }

    private func load(_ request: LoadKey, frameSize: CGSize) async {
        guard let url = request.url else {
            if self.url == nil {
                framed = nil
                source = nil
            }
            return
        }
        if request.live {
            guard source?.url != url else { return }
            let image = await PublicImageCache.shared.image(for: url, maxPixelSize: Self.liveMaxPixelSize)
            guard !Task.isCancelled else { return }
            guard let image else { failed = request; return }
            source = (url, image)
            return
        }
        guard let canvas = request.canvas, displayScale.isFinite, displayScale > 0 else { return }
        if let cached = PublicImageCache.shared.cachedFramedImage(for: url, canvas: canvas, framing: framing, fade: fade) {
            if framed?.image !== cached { framed = (url, framing, cached) }
            return
        }
        if framed?.url != url { framed = nil }
        let frame = frameSize
        let scale = displayScale
        let place = place
        let image = await PublicImageCache.shared.framedImage(for: url, canvas: canvas, framing: framing,
                                                              fade: fade) { pixels in
            FramedImageGeometry.placement(place(pixels, frame), scale: scale)
        }
        guard !Task.isCancelled else { return }
        guard let image else { failed = request; return }
        if framed?.url == url {
            framed = (url, framing, image)
        } else {
            withAnimation(PublicMotion.unfold) { framed = (url, framing, image) }
        }
    }
}
