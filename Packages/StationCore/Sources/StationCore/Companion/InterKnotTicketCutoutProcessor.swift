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
        guard sourcePNG.count <= 4 * 1024 * 1024,
              let pixels = StraightPNG.decode(sourcePNG),
              pixels.width == Int(originalSize.width),
              pixels.height == Int(originalSize.height),
              pixels.rgba.count == pixels.width * pixels.height * 4 else { return nil }
        var rgba = pixels.rgba
        let width = pixels.width
        let height = pixels.height
        let stride = width &* 4
        var artAcross = Span()
        var artDown = Span()
        var rows = [Span](repeating: Span(), count: height)
        var colFirst = [Int32](repeating: -1, count: width)
        var colLast = [Int32](repeating: -1, count: width)
        rgba.withUnsafeMutableBytes { rgbaRaw in
            rows.withUnsafeMutableBufferPointer { rowsBuf in
                colFirst.withUnsafeMutableBufferPointer { cfBuf in
                    colLast.withUnsafeMutableBufferPointer { clBuf in
                        guard let pRaw = rgbaRaw.baseAddress,
                              let rBase = rowsBuf.baseAddress,
                              let cfBase = cfBuf.baseAddress,
                              let clBase = clBuf.baseAddress else { return }
                        var y = 0
                        while y < height {
                            let y32 = Int32(y)
                            let rowRaw = pRaw + y &* stride
                            var rowArtFirst = Int.max
                            var rowArtLast = -1
                            var rowSpanFirst = Int.max
                            var rowSpanLast = -1
                            var x = 0
                            while x < width {
                                let px = UInt32(littleEndian: rowRaw.loadUnaligned(fromByteOffset: x &* 4, as: UInt32.self))
                                if px == 0 {
                                    x &+= 1
                                    continue
                                }
                                let alpha = px >> 24
                                if alpha > 64 {
                                    if x < rowArtFirst { rowArtFirst = x }
                                    rowArtLast = x
                                    if alpha >= 250 {
                                        if x < rowSpanFirst { rowSpanFirst = x }
                                        rowSpanLast = x
                                        if cfBase[x] < 0 { cfBase[x] = y32 }
                                        clBase[x] = y32
                                    }
                                } else {
                                    let r = px & 0xFF
                                    let g = (px >> 8) & 0xFF
                                    let b = (px >> 16) & 0xFF
                                    if r < 24 && g < 24 && b < 24 {
                                        rowRaw.storeBytes(of: UInt32(0), toByteOffset: x &* 4, as: UInt32.self)
                                    } else if alpha == 64 {
                                        if x < rowArtFirst { rowArtFirst = x }
                                        rowArtLast = x
                                    }
                                }
                                x &+= 1
                            }
                            if rowArtLast >= 0 {
                                if rowArtFirst < artAcross.first { artAcross.first = rowArtFirst }
                                if rowArtLast > artAcross.last { artAcross.last = rowArtLast }
                                if y < artDown.first { artDown.first = y }
                                artDown.last = y
                            }
                            rBase[y] = Span(first: rowSpanFirst, last: rowSpanLast)
                            y &+= 1
                        }
                    }
                }
            }
        }
        guard let art = artAcross.range, let artRows = artDown.range,
              let body = printedBody(rows: rows, colFirst: colFirst, colLast: colLast, width: width, height: height) else {
            return nil
        }
        let geometry = InterKnotTicketCatalog.Geometry(reach: .init(
            top: body.y.lowerBound - artRows.lowerBound, left: body.x.lowerBound - art.lowerBound,
            bottom: artRows.upperBound - body.y.upperBound, right: art.upperBound - body.x.upperBound
        ))

        let padding = InterKnotTicketCatalog.Geometry.padding
        let cropWidth = Int(geometry.imageSize.width)
        let cropHeight = Int(geometry.imageSize.height)
        let left = art.lowerBound - padding
        let top = artRows.lowerBound - padding
        let keptStart = max(left, 0)
        let keptEnd = min(art.upperBound + padding, width - 1)
        let keptBytes = (keptEnd - keptStart + 1) &* 4
        let dstXOffset = (keptStart - left) &* 4
        let cropStride = cropWidth &* 4
        var cropData = Data(count: cropStride &* cropHeight)
        rgba.withUnsafeBufferPointer { srcBuf in
            cropData.withUnsafeMutableBytes { dstRaw in
                guard let srcBase = srcBuf.baseAddress, let dstBase = dstRaw.baseAddress else { return }
                let yStart = max(top, 0)
                let yEnd = min(artRows.upperBound + padding, height - 1)
                var y = yStart
                while y <= yEnd {
                    let srcPtr = srcBase + y &* stride + keptStart &* 4
                    let dstPtr = dstBase + (y &- top) &* cropStride + dstXOffset
                    memcpy(dstPtr, srcPtr, keptBytes)
                    y &+= 1
                }
            }
        }
        return encode(cropData, size: geometry.imageSize).map { Cutout(png: $0, geometry: geometry) }
    }

    static func matchesCutout(_ data: Data, for ticket: InterKnotTicketCatalog.Ticket) -> Bool {
        pngSource(data, expectedSize: ticket.imageSize) != nil
    }

    private struct Span {
        var first = Int.max
        var last = -1

        var isValid: Bool { first <= last }
        var range: ClosedRange<Int>? { first <= last ? first...last : nil }
    }

    private static func printedBody(rows: [Span], colFirst: [Int32], colLast: [Int32], width maxX: Int, height maxY: Int)
        -> (x: ClosedRange<Int>, y: ClosedRange<Int>)? {
        var leftCounts = [Int](repeating: 0, count: maxX)
        var hasRow = false
        for span in rows where span.isValid {
            hasRow = true
            leftCounts[span.first] &+= 1
        }
        guard hasRow else { return nil }
        var left = 0
        var bestLeftCount = -1
        for x in 0..<maxX {
            let count = leftCounts[x]
            if count > bestLeftCount {
                bestLeftCount = count
                left = x
            }
        }
        guard bestLeftCount > 0 else { return nil }

        var bottomCounts = [Int](repeating: 0, count: maxY)
        var hasCol = false
        for x in 0..<maxX {
            let last = Int(colLast[x])
            if last >= 0 {
                hasCol = true
                bottomCounts[last] &+= 1
            }
        }
        guard hasCol else { return nil }
        var bottom = 0
        var bestBottomCount = -1
        for y in 0..<maxY {
            let count = bottomCounts[y]
            if count > bestBottomCount {
                bestBottomCount = count
                bottom = y
            }
        }
        guard bestBottomCount > 0 else { return nil }

        let bodyWidth = Int(InterKnotTicketCatalog.Geometry.bodySize.width)
        let bodyHeight = Int(InterKnotTicketCatalog.Geometry.bodySize.height)
        let right = left + bodyWidth - 1
        let top = bottom - bodyHeight + 1
        var rightMatches = 0
        for span in rows where span.isValid && span.last == right { rightMatches &+= 1 }
        var topMatches = 0
        let top32 = Int32(top)
        for x in 0..<maxX where colFirst[x] == top32 { topMatches &+= 1 }
        guard rightMatches >= bodyHeight / 8, topMatches >= bodyWidth / 8 else { return nil }
        return (left...right, top...bottom)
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
