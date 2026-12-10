import CoreGraphics
import SwiftUI

/// Remote art drawn at the rect `place` returns for the image's pixel size and the frame's point size.
/// At rest the frame shows one bitmap of its own size, drawn off the main actor by `PublicImageCache`.
/// While `live`, it draws the decoded source at the current rect instead, for a frame that changes on every animation step.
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
    let place: Place
    private let placeholder: Placeholder
    @Environment(\.displayScale) private var displayScale
    @State private var size = CGSize.zero
    @State private var framed: (url: URL, image: CGImage)?
    @State private var source: (url: URL, image: CGImage)?

    /// `framing` names the placement rule. Two rules at one frame size must use different names.
    public init(_ url: URL?, framing: String, live: Bool = false, fade: PublicEdgeFade? = nil,
                place: @escaping Place, @ViewBuilder placeholder: () -> Placeholder) {
        self.url = url
        self.framing = framing
        self.live = live
        self.fade = fade
        self.place = place
        self.placeholder = placeholder()
    }

    public var body: some View {
        let canvas = PublicPixelSize(size, scale: displayScale)
        let cached = url.flatMap { url in
            canvas.flatMap { PublicImageCache.shared.cachedFramedImage(for: url, canvas: $0, framing: framing, fade: fade) }
        }
        let rest = cached ?? (framed?.url == url ? framed?.image : nil)
        let liveSource = live ? (source?.url == url ? source?.image : nil) : nil
        Color.clear
            .overlay(alignment: .topLeading) {
                if let liveSource, let rect = place(CGSize(width: liveSource.width, height: liveSource.height), size) {
                    Image(decorative: liveSource, scale: displayScale).resizable()
                        .frame(width: rect.width, height: rect.height)
                        .offset(x: rect.minX, y: rect.minY)
                } else if let rest {
                    Image(decorative: rest, scale: displayScale).resizable()
                        .frame(width: size.width, height: size.height)
                        .transition(PublicReveal())
                } else {
                    placeholder
                        .frame(width: size.width, height: size.height)
                        .transition(.identity)
                }
            }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .task(id: LoadKey(url: url, canvas: canvas, framing: framing, fade: fade, live: live)) {
            await load(canvas: canvas)
        }
        .clipped()
        .accessibilityHidden(true)
    }

    private func load(canvas: PublicPixelSize?) async {
        guard let url else {
            framed = nil
            source = nil
            return
        }
        if live {
            guard source?.url != url,
                  let image = await PublicImageCache.shared.image(for: url, maxPixelSize: Self.liveMaxPixelSize),
                  !Task.isCancelled else { return }
            source = (url, image)
            return
        }
        guard let canvas else { return }
        if let cached = PublicImageCache.shared.cachedFramedImage(for: url, canvas: canvas, framing: framing, fade: fade) {
            if framed?.image !== cached { framed = (url, cached) }
            return
        }
        if framed?.url != url { framed = nil }
        let frame = size
        let scale = displayScale
        let place = place
        let image = await PublicImageCache.shared.framedImage(for: url, canvas: canvas, framing: framing,
                                                              fade: fade) { pixels in
            place(pixels, frame).map { CGRect(x: $0.minX * scale, y: $0.minY * scale,
                                              width: $0.width * scale, height: $0.height * scale) }
        }
        guard !Task.isCancelled, let image else { return }
        if framed?.url == url {
            framed = (url, image)
        } else {
            withAnimation(PublicMotion.unfold) { framed = (url, image) }
        }
    }
}
