import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum InterKnotTicketCutoutProcessor {
    private static let originalSize = CGSize(width: 680, height: 472)
    private static let padding = 2

    public static func process(_ sourcePNG: Data, for ticket: InterKnotTicketCatalog.Ticket) -> Data? {
        guard let source = pngSource(sourcePNG, expectedSize: originalSize),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.bitsPerComponent == 8, image.bitsPerPixel == 32, image.alphaInfo == .last,
              image.bitmapInfo.intersection(.byteOrderMask) != .byteOrder32Little,
              let pixels = image.dataProvider?.data else { return nil }

        let width = image.width
        let height = image.height
        let stride = image.bytesPerRow
        // Use straight RGBA. Premultiplication rounds low-alpha channels across the shadow threshold.
        var rgba = Array(pixels as Data)
        guard stride >= width * 4, rgba.count >= stride * height else { return nil }
        var artLeft = width
        var artTop = height
        var artRight = -1
        var artBottom = -1
        var bodyLeft = width
        var bodyTop = height
        var bodyRight = -1
        var bodyBottom = -1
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
                    artLeft = min(artLeft, x)
                    artTop = min(artTop, y)
                    artRight = max(artRight, x)
                    artBottom = y
                }
                // The handoff probes the body below the printed artwork and along two columns.
                if alpha >= 250 {
                    if y == 350 {
                        bodyLeft = min(bodyLeft, x)
                        bodyRight = x
                    }
                    if x == 100 { bodyTop = min(bodyTop, y) }
                    if x == 300 { bodyBottom = y }
                }
            }
        }
        guard artRight >= artLeft, artBottom >= artTop, bodyRight >= bodyLeft, bodyBottom >= bodyTop else { return nil }
        let left = max(artLeft - padding, 0)
        let top = max(artTop - padding, 0)
        let right = min(artRight + padding, width - 1)
        let bottom = min(artBottom + padding, height - 1)
        let size = CGSize(width: right - left + 1, height: bottom - top + 1)
        let body = CGRect(x: bodyLeft - left, y: bodyTop - top,
                          width: bodyRight - bodyLeft + 1, height: bodyBottom - bodyTop + 1)
        let overhang = InterKnotTicketCatalog.Insets(top: overhangPixels(bodyTop - artTop),
                                                   left: overhangPixels(bodyLeft - artLeft),
                                                   bottom: overhangPixels(artBottom - bodyBottom),
                                                   right: overhangPixels(artRight - bodyRight))
        guard size == ticket.imageSize, body == ticket.bodyRect, overhang == ticket.overhangPx else { return nil }

        let rowBytes = Int(size.width) * 4
        var crop = Data(capacity: rowBytes * Int(size.height))
        for y in top...bottom {
            let start = y * stride + left * 4
            crop.append(contentsOf: rgba[start..<(start + rowBytes)])
        }
        return encode(crop, size: size)
    }

    static func matchesCutout(_ data: Data, for ticket: InterKnotTicketCatalog.Ticket) -> Bool {
        pngSource(data, expectedSize: ticket.imageSize) != nil
    }

    private static func overhangPixels(_ distance: Int) -> Int {
        distance > 2 ? distance : 0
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
