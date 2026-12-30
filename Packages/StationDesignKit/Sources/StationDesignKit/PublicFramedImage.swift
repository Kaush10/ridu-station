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
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.displayScale) private var displayScale
    @State private var size = CGSize.zero
    @State private var failed: LoadKey?
    @State private var framed: (request: LoadKey, image: CGImage)?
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
        let fade = fade?.resolved(rightToLeft: layoutDirection == .rightToLeft)
        if let knownSize {
            let drawable = knownSize.isDrawableSize && displayScale.isFinite && displayScale > 0
            let canvas = drawable ? FramedImageGeometry.canvas(knownSize, scale: displayScale) : nil
            let request = LoadKey(url: url, canvas: live ? nil : canvas, framing: live ? "" : framing,
                                  fade: live ? nil : fade, live: live)
            let rest = drawable && !live ? restImage(request) : nil
            let liveSource = drawable && rest == nil ? liveImage : nil
            rendered(frame: knownSize, drawable: drawable, rest: rest, liveSource: liveSource, request: request)
                .frame(width: knownSize.width, height: knownSize.height, alignment: .topLeading)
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
                let target = LoadKey(url: url, canvas: FramedImageGeometry.canvas(frame, scale: displayScale),
                                     framing: framing, fade: fade, live: live)
                let rest = drawable && !live ? restImage(target) : nil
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
            interim(frame: frame) {
                Image(decorative: liveSource, scale: displayScale).resizable()
                    .frame(width: rect.width, height: rect.height)
                    .offset(x: rect.minX, y: rect.minY)
            }
        } else if let crop = rest ?? previousCrop(for: request) {
            let drawn = rest == nil && fade == nil ? Self.fill(crop, frame) : frame
            Image(decorative: crop, scale: displayScale).resizable()
                .frame(width: drawn.width, height: drawn.height)
                .frame(width: frame.width, height: frame.height, alignment: .top)
                .transition(PublicReveal())
        } else if url != nil && failed != request {
            interim(frame: frame) { PublicArtworkSkeleton() }.transition(.identity)
        } else {
            placeholder
                .frame(width: frame.width, height: frame.height)
                .transition(.identity)
        }
    }

    /// Boss art fills the frame, so the temporary mask must use the cropped frame's edges.
    @ViewBuilder private func interim(frame: CGSize, @ViewBuilder content: () -> some View) -> some View {
        if !live, let fade, fade == .endgameCard || fade == .endgameCeremony {
            content()
                .frame(width: frame.width, height: frame.height, alignment: .topLeading)
                .endgameArtFade(fade)
        } else {
            content()
        }
    }

    /// A crop made for another frame covers this one without stretching. A faded crop keeps its baked edges instead.
    private static func fill(_ crop: CGImage, _ frame: CGSize) -> CGSize {
        let width = CGFloat(crop.width), height = CGFloat(crop.height)
        let scale = max(frame.width / width, frame.height / height)
        return CGSize(width: width * scale, height: height * scale)
    }

    private func previousCrop(for request: LoadKey) -> CGImage? {
        guard let framed, framed.request.url == url, live || framed.request.fade == request.fade else { return nil }
        return framed.image
    }

    private func restImage(_ request: LoadKey) -> CGImage? {
        guard let url else { return nil }
        if framed?.request == request { return framed?.image }
        guard let canvas = request.canvas else { return nil }
        return PublicImageCache.shared.cachedFramedImage(for: url, canvas: canvas, framing: framing, fade: request.fade)
    }

    private var liveImage: CGImage? {
        guard let url else { return nil }
        if let source, source.url == url { return source.image }
        return PublicImageCache.shared.cachedImage(for: url, maxPixelSize: Self.liveMaxPixelSize)
    }

    private func load(_ request: LoadKey, frameSize: CGSize) async {
        if failed != nil, failed != request { failed = nil }
        guard let url = request.url else {
            framed = nil
            source = nil
            return
        }
        if request.live {
            guard source?.url != url else { return }
            if let liveImage {
                source = (url, liveImage)
                return
            }
            let image = await PublicArtRecovery.shared.load(url) {
                await PublicImageCache.shared.image(for: url, maxPixelSize: Self.liveMaxPixelSize)
            } onFailure: {
                failed = request
            }
            if let image { source = (url, image) }
            return
        }
        guard framed?.request != request, let canvas = request.canvas else { return }
        if let cached = PublicImageCache.shared.cachedFramedImage(for: url, canvas: canvas, framing: framing, fade: request.fade) {
            framed = (request, cached)
            return
        }
        if framed?.request.url != url { framed = nil }
        let frame = frameSize
        let scale = displayScale
        let place = place
        let image = await PublicArtRecovery.shared.load(url) {
            await PublicImageCache.shared.framedImage(for: url, canvas: canvas, framing: framing, fade: request.fade) { pixels in
                FramedImageGeometry.placement(place(pixels, frame), scale: scale)
            }
        } onFailure: {
            failed = request
        }
        guard let image else { return }
        if framed?.request.url == url {
            framed = (request, image)
        } else {
            withAnimation(PublicMotion.unfold) { framed = (request, image) }
        }
    }
}

public extension View {
    /// The uncropped source and supplied artwork use the same horizontal ramp as the cached boss crop.
    @ViewBuilder func endgameArtFade(_ fade: PublicEdgeFade) -> some View {
        if fade == .endgameCard || fade == .endgameCeremony {
            self.mask {
                LinearGradient(stops: fade == .endgameCard
                    ? [.init(color: .clear, location: 0), .init(color: .black, location: fade.leading)]
                    : [.init(color: .clear, location: 0), .init(color: .black, location: fade.sides),
                       .init(color: .black, location: 1 - fade.sides), .init(color: .clear, location: 1)],
                    startPoint: .leading, endPoint: .trailing)
                    .flipsForRightToLeftLayoutDirection(true)
            }
        } else {
            self
        }
    }
}
