import CoreGraphics
import Foundation
import ImageIO
import StationCore
import Testing
@testable import StationPublicUI

struct WidgetLibraryTests {
    @Test func onlyTheCurrentRevealedSlotCanDisplayCachedBossArt() async throws {
        let station = try await openScene(.today)
        await station.publishWidgetFacts()
        let source = PublicWidgetSource(snapshot: station.widgetSnapshot)
        let face = PublicWidgetBoard.face(source, at: station.inputs.now)
        let uid = try #require(face.proxy?.uid)
        let cycle = try #require(face.results?.assault)
        let ctx = try #require(CGContext(data: nil, width: 10, height: 10, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let image = try #require(ctx.makeImage())
        var preset = StationPreset(uid: uid, name: "Trial")
        preset.art = .boss
        preset.frame = .bleed
        preset.bossCycle = cycle.cycleID
        preset.bossName = try #require(cycle.runs?.first?.name)
        func visible(_ preset: StationPreset) -> Bool {
            PublicWidgetFaceView(kind: .endgame, face: face, size: .large, preset: preset, image: image).hasArt
        }
        #expect(visible(preset))
        preset.maskAll = true
        #expect(!visible(preset))
        preset.maskAll = false
        preset.bossCycle = cycle.cycleID + 1
        #expect(!visible(preset))
        preset.bossCycle = cycle.cycleID
        preset.bossName = nil
        #expect(!visible(preset))
    }


    #if os(iOS) && !RIDU_PAID_PASS
    @Test func studioOnlyOffersFreeFrames() {
        #expect(FrameGrid.frames == [.stock, .bleed])
    }
    #endif

    @Test func editsFollowThePresetButNeverCrossKindsOrProxies() throws {
        let library = WidgetLibrary(folder: URL.temporaryDirectory.appending(path: UUID().uuidString))
        let uid = try #require(GameUID(rawValue: "1000000042"))
        let other = try #require(GameUID(rawValue: "1000000043"))
        var preset = StationPreset(uid: uid, name: "Daily")
        preset.art = .photo
        preset.zoom = 1.5
        preset.frame = .chamfer
        let context = try #require(CGContext(data: nil, width: 32, height: 16, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let image = try #require(context.makeImage())
        try library.save(preset, image: image)
        #expect(library.resolve(id: preset.id, uid: other, kind: .station) == nil)
        #expect(library.resolve(id: preset.id, uid: uid, kind: .endgame) == nil)
        #expect(library.resolve(id: preset.id, uid: uid, kind: .station)?.frame == .bleed)
        #if RIDU_PAID_PASS
        try library.publish([StationCraft.pass])
        #expect(library.resolve(id: preset.id, uid: uid, kind: .station) == preset)
        #else
        let grants = library.folder.appending(path: "station-collections.json")
        try JSONEncoder().encode(["com.kaush.ridustation.craft"]).write(to: grants)
        #expect(library.resolve(id: preset.id, uid: uid, kind: .station)?.frame == .bleed)
        #endif
        var copy = preset
        copy.id = UUID()
        try library.save(copy, image: library.image(for: preset))
        preset.name = "Renamed"
        try library.save(preset, image: image)
        #expect(library.presets == [preset, copy])
        #expect(library.watchArt(for: uid) == nil)
        preset.art = .mindscape
        try library.save(preset, image: image)
        #expect(library.watchArt(for: uid) != nil)
        #expect(library.watchArt(for: other) == nil)
        #if RIDU_PAID_PASS
        try library.publish([])
        #endif
        let free = library.resolve(id: copy.id, uid: uid, kind: .station)
        #expect(free?.frame == .bleed)
        #expect(free?.zoom == 1.5)
        #expect(library.image(for: free)?.width == 32)
        try library.remove(preset)
        #expect(library.presets == [copy])
        #expect(library.image(for: preset) == nil)
        #expect(library.image(for: copy) != nil)
        try library.remove(copy)
        #expect(library.presets.isEmpty)
    }

    @Test func twelveMegapixelCustomPhotoDownsamplesToWidgetBudgetsAndPreservesFraming() throws {
        let folder = URL.temporaryDirectory.appending(path: "widget-budget-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = WidgetLibrary(folder: folder)
        let uid = try #require(GameUID(rawValue: "1000000099"))
        var preset = StationPreset(uid: uid, name: "HiRes")
        preset.art = .photo
        preset.frame = .bleed
        preset.zoom = 1.6
        preset.x = 0.2
        preset.y = -0.15

        let sourceContext = try #require(CGContext(data: nil, width: 4000, height: 3000, bitsPerComponent: 8,
                                                   bytesPerRow: 4000 * 4, space: CGColorSpaceCreateDeviceRGB(),
                                                   bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        sourceContext.setFillColor(CGColor(srgbRed: 0.25, green: 0.5, blue: 0.75, alpha: 1))
        sourceContext.fill(CGRect(x: 0, y: 0, width: 4000, height: 3000))
        let huge = try #require(sourceContext.makeImage())

        try library.save(preset, image: huge)

        let stored = try #require(library.image(for: preset))
        #expect(max(stored.width, stored.height) <= WidgetLibrary.storageMaxPixelSize)
        #expect(stored.width == 960 && stored.height == 720)

        // Simulate a legacy full-resolution 4000x3000 file already on disk in the App Group container.
        let legacyData = NSMutableData()
        let encoder = try #require(CGImageDestinationCreateWithData(legacyData, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(encoder, huge, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary)
        #expect(CGImageDestinationFinalize(encoder))
        try (legacyData as Data).write(to: folder.appending(path: "widget-\(preset.id).jpg"), options: .atomic)

        let small = try #require(library.image(for: preset, size: .small))
        #expect(small.width == 480 && small.height == 360)
        #expect(small.bytesPerRow * small.height <= 1024 * 1024)

        let medium = try #require(library.image(for: preset, size: .medium))
        #expect(medium.width == 680 && medium.height == 510)
        #expect(medium.bytesPerRow * medium.height <= 2 * 1024 * 1024)

        let large = try #require(library.image(for: preset, size: .large))
        #expect(large.width == 680 && large.height == 510)
        #expect(large.bytesPerRow * large.height <= 2 * 1024 * 1024)

        #expect(library.image(for: preset, size: .circular) == nil)
        #expect(library.image(for: preset, size: .rectangular) == nil)
        #expect(library.image(for: preset, size: .inline) == nil)

        var stock = preset
        stock.frame = .stock
        #expect(library.image(for: stock, size: .medium) == nil)

        // Verify zero framing or aspect-fill regression vs the 4000x3000 original.
        for (size, decoded) in [(PublicWidgetSize.small, small), (.medium, medium), (.large, large)] {
            let fullLayout = WidgetBackdrop.placement(imageSize: CGSize(width: 4000, height: 3000),
                                                      in: size.canvas, preset: preset, large: size == .large)
            let downsampledLayout = WidgetBackdrop.placement(imageSize: CGSize(width: decoded.width, height: decoded.height),
                                                             in: size.canvas, preset: preset, large: size == .large)
            #expect(abs(fullLayout.box.width - downsampledLayout.box.width) < 0.5)
            #expect(abs(fullLayout.box.height - downsampledLayout.box.height) < 0.5)
            #expect(abs(fullLayout.offset.width - downsampledLayout.offset.width) < 0.5)
            #expect(abs(fullLayout.offset.height - downsampledLayout.offset.height) < 0.5)
        }

        // Verify Live Activity portrait caching & decoding stays strictly bounded.
        let trial = PublicWidgetSnapshot.Trial(AssaultCycle.Run(boss: "Dead End Butcher", stars: 3, score: 25_000))
        try library.cachePortrait(huge, for: trial)
        let portrait = try #require(library.livePortrait(for: trial))
        #expect(max(portrait.width, portrait.height) <= WidgetLibrary.livePortraitMaxPixelSize)
        #expect(portrait.bytesPerRow * portrait.height <= 1024 * 1024)
    }
}
