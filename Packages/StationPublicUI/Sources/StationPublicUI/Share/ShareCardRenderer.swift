import CoreGraphics
import Foundation
import StationDesignKit
import SwiftUI

/// Prints a card to a full-size image.
///
/// `ImageRenderer` only runs on the main actor, so a whole card in one call would hold the screen for as long as it
/// takes to draw. This prints a strip at a time instead, gives the main actor back after each one, and does the rest
/// off it: decoding the pictures, joining the strips and writing the PNG.
nonisolated enum ShareCardRenderer {
    static let scale: CGFloat = 3

    enum Failure: Error { case strip, encoding }

    /// The finished card as PNG data.
    static func png(_ sheet: ShareCardSheet, loading loader: ShareCardArtwork.Loader? = nil) async throws -> Data {
        let image = try await image(sheet, loading: loader)
        return try await encode(image)
    }

    /// The finished card at export size.
    @concurrent
    static func image(_ sheet: ShareCardSheet, loading loader: ShareCardArtwork.Loader? = nil) async throws -> CGImage {
        let requests = sheet.artworkRequests
        let artwork = if let loader { await ShareCardArtwork.load(requests, with: loader) } else { await ShareCardArtwork.load(requests) }
        try Task.checkCancellation()
        let page = try ShareCardPage(size: sheet.size, scale: scale)
        for band in bands(of: sheet.size) {
            var attempts = 0
            repeat {
                guard attempts < attemptLimit else { throw Failure.strip }
                attempts += 1
                if let strip = await strip(band, of: sheet, artwork: artwork) { page.place(strip, at: band) }
                try Task.checkCancellation()
                await Task.yield()
            } while page.isBlank(at: band)
        }
        guard let image = page.image() else { throw Failure.strip }
        return image
    }

    @concurrent
    private static func encode(_ image: CGImage) async throws -> Data {
        guard let data = PublicImageCache.pngData(from: image) else { throw Failure.encoding }
        return data
    }

    /// Strips of at most `stripArea` square points, so a wide card gets shorter ones and each takes about as long.
    static func bands(of size: CGSize) -> [CGRect] {
        let height = max(1, (stripArea / size.width).rounded(.down))
        return stride(from: 0, to: size.height, by: height).map {
            CGRect(x: 0, y: $0, width: size.width, height: min(height, size.height - $0))
        }
    }

    /// Small enough to hold the main actor for a frame or so, large enough that a card isn't mostly overhead.
    private static let stripArea: CGFloat = 48_000
    /// The first strip after a cold launch can come back empty while the GPU is still building its shaders.
    private static let attemptLimit = 4

    @MainActor
    private static func strip(_ band: CGRect, of sheet: ShareCardSheet, artwork: ShareCardArtwork) -> CGImage? {
        let renderer = ImageRenderer(content: ShareCardCanvas(sheet: sheet, artwork: artwork, band: band)
            .frame(width: band.width, height: band.height))
        renderer.scale = scale
        return renderer.cgImage
    }
}

/// The bitmap a card is assembled in. Only the task that prints the card touches it.
private nonisolated final class ShareCardPage {
    private let context: CGContext
    private let scale: CGFloat

    init(size: CGSize, scale: CGFloat) throws {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw ShareCardRenderer.Failure.strip }
        context.interpolationQuality = .none
        context.setBlendMode(.copy)
        self.context = context
        self.scale = scale
    }

    func place(_ strip: CGImage, at band: CGRect) {
        context.draw(strip, in: CGRect(x: band.minX * scale, y: CGFloat(context.height) - band.maxY * scale,
                                       width: band.width * scale, height: band.height * scale))
    }

    /// Every card's body is solid across its middle, so a strip with a clear middle was never drawn.
    func isBlank(at band: CGRect) -> Bool {
        guard let pixels = context.data else { return true }
        let x = context.width / 2, y = Int(band.midY * scale)
        return pixels.load(fromByteOffset: y * context.bytesPerRow + x * 4 + 3, as: UInt8.self) == 0
    }

    func image() -> CGImage? { context.makeImage() }
}
