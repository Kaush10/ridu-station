import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import StationPublicUI

struct BrushWordmarkTests {
    private struct PixelBuffer {
        let width: Int
        let height: Int
        let bytes: [UInt8]

        init(_ image: CGImage) throws {
            width = image.width
            height = image.height
            var data = [UInt8](repeating: 0, count: width * height * 4)
            let colorSpace = try #require(CGColorSpace(name: CGColorSpace.sRGB))
            let context = try #require(CGContext(
                data: &data,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            bytes = data
        }

        func pixel(x: Int, y: Int) -> (r: Int, g: Int, b: Int, a: Int) {
            let index = (y * width + x) * 4
            let a = Int(bytes[index + 3])
            guard a > 0 else { return (0, 0, 0, 0) }
            let r = min(255, Int((Double(bytes[index]) * 255.0 / Double(a)).rounded()))
            let g = min(255, Int((Double(bytes[index + 1]) * 255.0 / Double(a)).rounded()))
            let b = min(255, Int((Double(bytes[index + 2]) * 255.0 / Double(a)).rounded()))
            return (r, g, b, a)
        }
    }

    @Test func theHeadDrawsEveryWordmarkAt35Point2() {
        #expect(BrushWordmark.height == 35.2)
    }

    @Test(arguments: [(BrushWordmark.Name.agents, 124), (.codex, 106)])
    @MainActor func theOpenAgentsAndCodexHeadsWearTheFlatWhiteWordmarkAtPaperSize(_ name: BrushWordmark.Name, width: Int) throws {
        let renderer = ImageRenderer(content: BrushWordmark(name, finish: .white))
        renderer.scale = 3
        let pixels = try PixelBuffer(try #require(renderer.cgImage))
        #expect(abs(pixels.width - width * 3) <= 1)
        var glyphRows: [Int] = []
        var opaque: [(r: Int, g: Int, b: Int, a: Int)] = []
        for y in 0..<pixels.height {
            for x in 0..<pixels.width where pixels.pixel(x: x, y: y).a > 0 {
                glyphRows.append(y)
                if pixels.pixel(x: x, y: y).a == 255 { opaque.append(pixels.pixel(x: x, y: y)) }
            }
        }
        let rows = try #require(glyphRows.max()) - (try #require(glyphRows.min())) + 1
        #expect(rows <= 31 * 3)
        #expect(!opaque.isEmpty)
        #expect(opaque.allSatisfy { $0.r == 255 && $0.g == 255 && $0.b == 255 })
    }

    @Test func allWordmarksBakeWithUnclippedCanvasPadding() throws {
        for name in BrushWordmark.Name.allCases {
            let source = try #require(BrushWordmark.images[name])
            let baked = try #require(BrushWordmark.bakedImages[name])
            let pxPerPt = CGFloat(source.height) / BrushWordmark.height
            let minPadY = Int(ceil(2.5 * pxPerPt))

            #expect(baked.image.width > source.width)
            #expect(baked.image.height >= source.height + minPadY * 2)
            #expect(baked.glyphRect.width == CGFloat(source.width))
            #expect(baked.glyphRect.height == CGFloat(source.height))
            #expect(baked.verticalBleed > 0)
            #expect(baked.horizontalBleed > 0)

            let buffer = try PixelBuffer(baked.image)
            let nonEmptyPixels = stride(from: 3, to: buffer.bytes.count, by: 4).count { buffer.bytes[$0] > 0 }
            #expect(nonEmptyPixels > 0)
        }
    }

    @Test(arguments: [BrushWordmark.Name.today, .codex])
    func bakedPixelsMatchBlindAnodizedCNCOptics(_ name: BrushWordmark.Name) throws {
        let source = try #require(BrushWordmark.images[name])
        let baked = try #require(BrushWordmark.bakedImages[name])
        let sourcePixels = try PixelBuffer(source)
        let bakedPixels = try PixelBuffer(baked.image)

        let padX = Int(baked.glyphRect.minX.rounded())
        let padY = baked.image.height - Int(baked.glyphRect.maxY.rounded())
        #expect(padX > 0 && padY > 0)

        var interiorLuma: [Double] = []
        var maxInteriorRGB = (r: 0, g: 0, b: 0)
        var minInteriorRGB = (r: 255, g: 255, b: 255)
        var upperRimLuma: [Double] = []
        var lowerFloorLuma: [Double] = []
        var lowerCatchAlphas: [Double] = []
        var lowerCatchBrightCount = 0
        var upperOutsideAlphas: [Int] = []

        for sy in 2..<(source.height - 2) {
            for sx in 2..<(source.width - 2) {
                let sAlpha = sourcePixels.pixel(x: sx, y: sy).a
                guard sAlpha >= 250 else { continue }
                let bx = sx + padX
                let by = sy + padY
                let p = bakedPixels.pixel(x: bx, y: by)
                let luma = 0.2126 * Double(p.r) + 0.7152 * Double(p.g) + 0.0722 * Double(p.b)

                let above2 = sourcePixels.pixel(x: sx, y: sy - 2).a
                let below2 = sourcePixels.pixel(x: sx, y: sy + 2).a

                if above2 >= 250 && below2 >= 250 {
                    interiorLuma.append(luma)
                    maxInteriorRGB = (max(maxInteriorRGB.r, p.r), max(maxInteriorRGB.g, p.g), max(maxInteriorRGB.b, p.b))
                    minInteriorRGB = (min(minInteriorRGB.r, p.r), min(minInteriorRGB.g, p.g), min(minInteriorRGB.b, p.b))
                }

                if above2 == 0 && below2 >= 250 {
                    upperRimLuma.append(luma)
                }

                if sy >= 12 && sourcePixels.pixel(x: sx, y: sy - 10).a >= 250 && below2 == 0 {
                    lowerFloorLuma.append(luma)
                }

                if below2 == 0 && sy + 4 < source.height && sourcePixels.pixel(x: sx, y: sy + 4).a == 0 {
                    let catchPixel = bakedPixels.pixel(x: bx, y: by + 2)
                    if catchPixel.a > 0 {
                        lowerCatchAlphas.append(Double(catchPixel.a) / 255.0)
                        if catchPixel.r >= 230 && catchPixel.g >= 230 && catchPixel.b >= 230 {
                            lowerCatchBrightCount += 1
                        }
                    }
                }

                if above2 == 0 && sy >= 8 && (2...8).allSatisfy({ sourcePixels.pixel(x: sx, y: sy - $0).a == 0 }) {
                    upperOutsideAlphas.append(bakedPixels.pixel(x: bx, y: by - 2).a)
                }
            }
        }

        #expect(!interiorLuma.isEmpty)
        #expect(maxInteriorRGB.r <= 40 && maxInteriorRGB.g <= 42 && maxInteriorRGB.b <= 46)
        #expect(minInteriorRGB.r >= 5 && minInteriorRGB.g >= 6 && minInteriorRGB.b >= 7)
        #expect(!upperRimLuma.isEmpty)
        #expect(!lowerFloorLuma.isEmpty)
        #expect(!lowerCatchAlphas.isEmpty)
        #expect(!upperOutsideAlphas.isEmpty)

        let meanUpperRim = upperRimLuma.reduce(0, +) / Double(upperRimLuma.count)
        let meanLowerFloor = lowerFloorLuma.reduce(0, +) / Double(lowerFloorLuma.count)
        #expect(meanUpperRim < meanLowerFloor - 4.0)

        if !lowerCatchAlphas.isEmpty {
            let meanCatchAlpha = lowerCatchAlphas.reduce(0, +) / Double(lowerCatchAlphas.count)
            #expect(meanCatchAlpha >= 0.15 && meanCatchAlpha <= 0.28)
            #expect(Double(lowerCatchBrightCount) / Double(lowerCatchAlphas.count) >= 0.9)
        }

        let maxUpperOutsideAlpha = upperOutsideAlphas.max() ?? 255
        #expect(maxUpperOutsideAlpha == 0)
    }

    @Test func todayBottomTipBevelIsNotClippedAtCanvasEdge() throws {
        let source = try #require(BrushWordmark.images[.today])
        let baked = try #require(BrushWordmark.bakedImages[.today])
        let sourcePixels = try PixelBuffer(source)
        let bakedPixels = try PixelBuffer(baked.image)

        let padX = Int(baked.glyphRect.minX.rounded())
        let padY = baked.image.height - Int(baked.glyphRect.maxY.rounded())
        let bottomOpaqueY = source.height - 2
        let catchY = bottomOpaqueY + padY + 3
        try #require(catchY < baked.image.height)
        #expect(catchY >= source.height + padY)

        var foundBottomTipCatchLight = false
        for sx in 0..<source.width where sourcePixels.pixel(x: sx, y: bottomOpaqueY).a >= 250 {
            let catchPixel = bakedPixels.pixel(x: sx + padX, y: catchY)
            if catchPixel.a >= 35 && catchPixel.r >= 230 && catchPixel.g >= 230 && catchPixel.b >= 230 {
                foundBottomTipCatchLight = true
                break
            }
        }
        #expect(foundBottomTipCatchLight)
    }
}
