import CoreGraphics

nonisolated enum WEngineDiscCrop {
    /// HoYoWiki exports have varying transparent margins or a flat, dark matte.
    static func rect(_ image: CGImage) -> CGRect? {
        let width = image.width, height = image.height
        let format = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: format),
              let data = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        defer { withExtendedLifetime(context) {} }
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        func brightness(_ i: Int) -> Int {
            Int(pixels[i]) + Int(pixels[i + 1]) + Int(pixels[i + 2])
        }
        let transparent = pixels[3] < 128
        let matte = brightness(0)
        func foreground(_ x: Int, _ y: Int) -> Bool {
            let i = (y * width + x) * 4
            return transparent ? pixels[i + 3] >= 128 : abs(brightness(i) - matte) > 3 * 15
        }

        // Median near each axis ignores isolated compression noise and rim highlights.
        func margin(_ length: Int, across: Int, contains: (Int, Int) -> Bool) -> Int {
            let depths = (-4...4).map { offset in
                let line = across / 2 + across * offset / 100
                return (0..<length / 2).first { contains($0, line) } ?? length / 2
            }
            return depths.sorted()[4]
        }
        let left = margin(width, across: height, contains: foreground)
        let right = margin(width, across: height) { foreground(width - 1 - $0, $1) }
        let top = margin(height, across: width) { foreground($1, $0) }
        let bottom = margin(height, across: width) { foreground($1, height - 1 - $0) }
        let w = width - left - right, h = height - top - bottom
        let diameter = min(w, h)
        guard diameter > min(width, height) * 2 / 3, abs(w - h) <= diameter / 10 else { return nil }

        // Tuck the antialiased outer edge just under the circular mask.
        let side = diameter * 98 / 100
        return CGRect(x: left + (w - side) / 2, y: top + (h - side) / 2, width: side, height: side)
    }
}
