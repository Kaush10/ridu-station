import CoreGraphics
import StationDesignKit
import SwiftUI
import UniformTypeIdentifiers

nonisolated enum RenderedSharePNGError: Error {
    case renderFailed
    case encodeFailed
}

nonisolated struct RenderedSharePNG: Transferable, Sendable {
    let render: @Sendable () async -> CGImage?

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { item in
            guard let cgImage = await item.render() else {
                throw RenderedSharePNGError.renderFailed
            }
            let data = await Task.detached(priority: .userInitiated) {
                PublicImageCache.pngData(from: cgImage)
            }.value
            guard let data else {
                throw RenderedSharePNGError.encodeFailed
            }
            return data
        }
    }

    @MainActor
    static func renderCard<Card: View>(_ card: Card, padding: CGFloat = 16, scale: CGFloat) -> CGImage? {
        let renderer = ImageRenderer(content: card.padding(padding).background(PublicColor.ground).environment(\.colorScheme, .dark))
        renderer.scale = scale
        return renderer.cgImage
    }
}
