import CoreGraphics
import Foundation
import StationDesignKit

/// The decoded pictures a card draws, keyed by address. A picture that could not be read is simply absent, and the
/// card draws its place without it.
nonisolated struct ShareCardArtwork: Sendable {
    struct Request: Hashable, Sendable {
        let url: URL
        /// The longest side the picture needs at export scale.
        let pixels: Int
    }

    typealias Loader = @Sendable (URL, Int) async -> CGImage?

    /// Stands in until the pictures arrive: the card keeps their places empty instead of drawing what replaces them.
    static let loading = ShareCardArtwork(isLoading: true)

    private var images: [URL: CGImage] = [:]
    private var isLoading = false

    private init(isLoading: Bool) {
        self.isLoading = isLoading
    }

    init() {}

    subscript(url: URL?) -> CGImage? { url.flatMap { images[$0] } }

    /// Whether the card should leave room for this picture.
    func expects(_ url: URL?) -> Bool { url != nil && (isLoading || self[url] != nil) }

    /// Decodes every request off the main thread, in parallel.
    static func load(_ requests: [Request], with loader: @escaping Loader = cached) async -> ShareCardArtwork {
        let largest = requests.reduce(into: [URL: Int]()) { $0[$1.url] = max($0[$1.url] ?? 0, $1.pixels) }
        return await withTaskGroup(of: (URL, CGImage?).self) { group in
            for (url, pixels) in largest {
                group.addTask { (url, await loader(url, pixels)) }
            }
            var artwork = ShareCardArtwork()
            for await (url, image) in group { artwork.images[url] = image }
            return artwork
        }
    }

    private static let cached: Loader = { url, pixels in
        await PublicImageCache.shared.image(for: url, maxPixelSize: pixels)
    }
}
