import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum InterKnotTicketCutoutProcessor {
    public struct Cutout: Hashable, Sendable {
        public let png: Data
        public let geometry: InterKnotTicketCatalog.Geometry
    }

    static let originalSize = CGSize(width: 680, height: 472)

    /// Cuts a cataloged ticket out of its original. Nil when the original no longer matches the catalog's geometry.
    public static func process(_ sourcePNG: Data, for ticket: InterKnotTicketCatalog.Ticket) -> Data? {
        guard let measured = cutout(from: sourcePNG), measured.geometry == ticket.geometry else { return nil }
        return measured.png
    }

    /// Cuts any ticket out of its original, clearing the drop shadow, and measures it. Nil for an image that isn't a
    /// ticket.
    ///
    /// The shadow threshold is tuned on the PNG's straight bytes, so they are read from its scanlines rather than
    /// from ImageIO: iOS decodes PNGs premultiplied, which rounds low-alpha colour across the threshold.
    public static func cutout(from sourcePNG: Data) -> Cutout? {
        guard pngSource(sourcePNG, expectedSize: originalSize) != nil,
              let pixels = StraightPNG.decode(sourcePNG),
              pixels.width == Int(originalSize.width),
              pixels.height == Int(originalSize.height),
              pixels.rgba.count == pixels.width * pixels.height * 4 else { return nil }
        var rgba = pixels.rgba
        let width = pixels.width
        let height = pixels.height
        let stride = width * 4
        var artAcross = Span()
        var artDown = Span()
        var rows = [Span](repeating: Span(), count: height)
        var columns = [Span](repeating: Span(), count: width)
        for y in 0..<height {
            for x in 0..<width {
                let pixel = y * stride + x * 4
                let alpha = rgba[pixel + 3]
                if alpha <= 64, max(rgba[pixel], rgba[pixel + 1], rgba[pixel + 2]) < 24 {
                    rgba[pixel] = 0
                    rgba[pixel + 1] = 0
                    rgba[pixel + 2] = 0
                    rgba[pixel + 3] = 0
                    continue
                }
                if alpha >= 64 {
                    artAcross.add(x)
                    artDown.add(y)
                }
                if alpha >= 250 {
                    rows[y].add(x)
                    columns[x].add(y)
                }
            }
        }
        guard let art = artAcross.range, let artRows = artDown.range,
              let body = printedBody(rows: rows.compactMap(\.range), columns: columns.compactMap(\.range)) else {
            return nil
        }
        let geometry = InterKnotTicketCatalog.Geometry(reach: .init(
            top: body.y.lowerBound - artRows.lowerBound, left: body.x.lowerBound - art.lowerBound,
            bottom: artRows.upperBound - body.y.upperBound, right: art.upperBound - body.x.upperBound
        ))

        // Art that touches the original's edge still gets its margin, left clear.
        let padding = InterKnotTicketCatalog.Geometry.padding
        let cropWidth = Int(geometry.imageSize.width)
        let left = art.lowerBound - padding
        let top = artRows.lowerBound - padding
        let kept = max(left, 0)...min(art.upperBound + padding, width - 1)
        var crop = [UInt8](repeating: 0, count: cropWidth * Int(geometry.imageSize.height) * 4)
        for y in max(top, 0)...min(artRows.upperBound + padding, height - 1) {
            let source = y * stride + kept.lowerBound * 4
            let target = ((y - top) * cropWidth + kept.lowerBound - left) * 4
            crop.replaceSubrange(target..<(target + kept.count * 4), with: rgba[source..<(source + kept.count * 4)])
        }
        return encode(Data(crop), size: geometry.imageSize).map { Cutout(png: $0, geometry: geometry) }
    }

    static func matchesCutout(_ data: Data, for ticket: InterKnotTicketCatalog.Ticket) -> Bool {
        pngSource(data, expectedSize: ticket.imageSize) != nil
    }

    /// The first and last position seen along a line of pixels.
    private struct Span {
        private var first = Int.max
        private var last = -1

        mutating func add(_ position: Int) {
            first = min(first, position)
            last = max(last, position)
        }

        var range: ClosedRange<Int>? { first <= last ? first...last : nil }
    }

    /// The printed body. Art covers parts of its edges and the notches cut into them, so its left and bottom edges are
    /// the ones most rows and columns share. The other two then have a known place, and an eighth of their length
    /// must show there.
    private static func printedBody(rows: [ClosedRange<Int>],
                                    columns: [ClosedRange<Int>]) -> (x: ClosedRange<Int>, y: ClosedRange<Int>)? {
        guard let left = mostCommon(rows.map(\.lowerBound)), let bottom = mostCommon(columns.map(\.upperBound)) else {
            return nil
        }
        let width = Int(InterKnotTicketCatalog.Geometry.bodySize.width)
        let height = Int(InterKnotTicketCatalog.Geometry.bodySize.height)
        let right = left + width - 1
        let top = bottom - height + 1
        guard rows.count(where: { $0.upperBound == right }) >= height / 8,
              columns.count(where: { $0.lowerBound == top }) >= width / 8 else { return nil }
        return (left...right, top...bottom)
    }

    private static func mostCommon(_ positions: [Int]) -> Int? {
        Dictionary(grouping: positions, by: \.self).max { ($0.value.count, $1.key) < ($1.value.count, $0.key) }?.key
    }

    private static func pngSource(_ data: Data, expectedSize: CGSize) -> CGImageSource? {
        guard data.count <= 4 * 1024 * 1024,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetType(source) as String? == UTType.png.identifier,
              CGImageSourceGetStatus(source) == .statusComplete,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              properties[kCGImagePropertyPixelWidth] as? Int == Int(expectedSize.width),
              properties[kCGImagePropertyPixelHeight] as? Int == Int(expectedSize.height) else { return nil }
        return source
    }

    private static func encode(_ rgba: Data, size: CGSize) -> Data? {
        guard let provider = CGDataProvider(data: rgba as CFData),
              let image = CGImage(width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                  bitsPerPixel: 32, bytesPerRow: Int(size.width) * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
