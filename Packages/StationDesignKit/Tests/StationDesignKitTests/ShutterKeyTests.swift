import SwiftUI
import Testing
@testable import StationDesignKit

struct ShutterKeyTests {
    @Test func progressAndReceiptsSurviveDisablingRepeatTaps() {
        #expect(ShutterState(phase: .ready, enabled: true, pressed: false) == .raised)
        #expect(ShutterState(phase: .ready, enabled: true, pressed: true) == .held)
        #expect(ShutterState(phase: .ready, enabled: false, pressed: true) == .disabled)
        for pressed in [true, false] {
            #expect(ShutterState(phase: .working, enabled: false, pressed: pressed) == .working)
            #expect(ShutterState(phase: .confirmed, enabled: false, pressed: pressed) == .confirmed)
        }
    }

    @Test func compactKeyKeepsItsWidthWhileWorking() throws {
        for kind in [PublicKeyKind.lit, .metal] {
            func width(_ phase: PublicKeyPhase) throws -> Int {
                let key = Button("Restore") {}
                    .buttonStyle(PublicKeyStyle(kind: kind, height: PublicMetric.keyCompact, label: PublicType.keyLabel,
                                                padding: 14, fillsWidth: false, phase: phase))
                    .disabled(phase != .ready)
                    .fixedSize()
                return try #require(ImageRenderer(content: key).cgImage).width
            }
            let ready = try width(.ready)
            #expect(try width(.working) == ready)
            #expect(try width(.confirmed) == ready)
        }
    }

    @Test func onlyOneVisibleKeyGetsTheIdleReflection() {
        let lights = ShutterLights()
        let secondary = UUID(), primary = UUID(), next = UUID()
        lights.update(secondary, silver: false, visible: true)
        #expect(lights.lead == secondary)
        lights.update(primary, silver: true, visible: true)
        lights.update(next, silver: false, visible: true)
        #expect(lights.lead == primary)
        lights.update(primary, silver: true, visible: false)
        #expect(lights.lead == next)
        lights.update(next, silver: false, visible: false)
        lights.update(secondary, silver: false, visible: false)
        #expect(lights.lead == nil)
    }

    @Test(arguments: [32, 44, 52, 55] as [CGFloat])
    func raisedAndRecessedPlatesDrawInsideTheSameHousing(height: CGFloat) throws {
        func luma(_ kind: PublicKeyKind, surface: StationSheetSurface = .solid,
                  pressed: Bool = false, phase: PublicKeyPhase = .ready, enabled: Bool = true) throws -> Int {
            let key = Text("Agent").frame(maxWidth: .infinity).frame(height: height)
                .modifier(ShutterKey(kind: kind, height: height, label: PublicType.keyLabel, ink: nil, phase: phase))
                .environment(\.publicChromePressed, pressed)
                .environment(\.stationSheetSurface, surface)
                .disabled(!enabled)
                .frame(width: 206)
                .background(PublicColor.chromeGraphiteLit)
            let renderer = ImageRenderer(content: key)
            renderer.scale = 2
            let image = try #require(renderer.cgImage)
            #expect(image.width == 412)
            #expect(image.height == Int(height * 2))
            let context = try #require(CGContext(data: nil, width: image.width, height: image.height,
                                                 bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                                 space: CGColorSpaceCreateDeviceRGB(),
                                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
            // Average a complete grain cycle. A one-point press otherwise swaps a groove for a highlight.
            let center = image.height / 2
            var total = 0
            for y in (center - 2)..<(center + 2) {
                let sample = y * context.bytesPerRow + 110 * 4
                #expect(bytes[sample + 3] == 255)
                total += Int(bytes[sample + 1])
            }
            return total / 4
        }
        let silver = try luma(.lit)
        let graphite = try luma(.metal)
        let heldSilver = try luma(.lit, pressed: true)
        let heldGraphite = try luma(.metal, pressed: true)
        #expect(heldSilver < silver && heldSilver > silver * 9 / 10)
        #expect(heldGraphite < graphite && heldGraphite > graphite * 8 / 10)
        #expect(silver > 190)
        #expect((42...100).contains(graphite))
        #expect(try luma(.lit, enabled: false) < graphite)
        for kind in [PublicKeyKind.lit, .metal] {
            for surface in [StationSheetSurface.solid, .glass] {
                let ready = try luma(kind, surface: surface)
                let held = try luma(kind, surface: surface, pressed: true)
                let working = try luma(kind, surface: surface, phase: .working, enabled: false)
                #expect(held < ready)
                #expect(abs(working - held) <= 1)
                #expect(kind == .lit ? working > 160 : working < 110)
            }
        }
        #expect(try luma(.lit, surface: .glass) != silver)
        #expect(try luma(.metal, surface: .glass) != graphite)
        #expect(try luma(.lit, phase: .confirmed, enabled: false) < graphite)
    }

    @Test(arguments: [32, 44, 48, 52] as [CGFloat])
    func receiptSitsCenteredWithoutTheBrightPlateShowingAtItsEdge(height: CGFloat) throws {
        for kind in [PublicKeyKind.lit, .metal] {
            let key = Color.clear.frame(width: 124, height: height)
                .modifier(ShutterKey(kind: kind, height: height, label: PublicType.keyLabel, ink: nil, phase: .confirmed))
                .background(PublicColor.ground)
            let renderer = ImageRenderer(content: key)
            renderer.scale = 3
            let image = try #require(renderer.cgImage)
            let (width, rows) = (image.width, image.height)
            let context = try #require(CGContext(data: nil, width: width, height: rows, bitsPerComponent: 8,
                                                 bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: rows))
            let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
            func pixel(_ x: Int, _ y: Int) -> (green: Int, blue: Int) {
                let start = y * context.bytesPerRow + x * 4
                return (Int(bytes[start + 1]), Int(bytes[start + 2]))
            }
            // The receipt is the only green part. Its housing is a blue gray.
            let column = (0..<rows).filter { pixel(width / 2, $0).green > pixel(width / 2, $0).blue }
            let row = (0..<width).filter { pixel($0, rows / 2).green > pixel($0, rows / 2).blue }
            let top = try #require(column.first), bottom = try #require(column.last)
            let leading = try #require(row.first), trailing = try #require(row.last)
            #expect(top == rows - 1 - bottom)
            #expect(leading == width - 1 - trailing)
            #expect(top == leading)
            let brightest = (0..<rows).flatMap { y in (0..<width).map { pixel($0, y).green } }.max()
            #expect(try #require(brightest) < 60)
        }
    }
}
