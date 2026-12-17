import CoreGraphics
import Foundation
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
        try JSONEncoder().encode([StationCraft.pass]).write(to: grants)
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
}
