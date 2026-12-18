import Foundation
import Testing
@testable import StationPublicUI

struct ArtworkFramingTests {
    @Test func pinchKeepsThePointUnderTheFingersAndDragScalesWithTheViewport() {
        let anchor = CGPoint(x: 0.75, y: 0.25)
        let crop = ArtworkCrop().moving(by: .zero, zoom: 2, around: anchor)
        let frame = CGSize(width: 400, height: 200)
        let point = CGRect(x: 300, y: 50, width: 25, height: 40)
        #expect(crop.place(point, in: frame) == CGRect(x: 300, y: 50, width: 50, height: 80))
        let moved = crop.moving(by: CGSize(width: -0.125, height: 0.25), zoom: 1, around: .zero)
        #expect(moved.place(point, in: frame).origin == CGPoint(x: 250, y: 100))
        let small = moved.place(CGRect(x: 150, y: 25, width: 12.5, height: 20), in: CGSize(width: 200, height: 100))
        #expect(small == CGRect(x: 125, y: 50, width: 25, height: 40))
    }

    @Test func defaultsFollowTheGroupAndSurfaceWhileExceptionsSurviveNewDefaultsAndReloads() throws {
        let first = ArtworkSlot(.agent, .drawer, "101")
        let future = ArtworkSlot(.agent, .drawer, "501")
        var edits = ArtworkSettings()
        edits.crops[first.group] = ArtworkCrop(scale: 1.5)
        edits.crops[first.key] = ArtworkCrop(scale: 0.8)
        edits.crops[first.group] = ArtworkCrop(x: 0.1)
        let loaded = try JSONDecoder().decode(ArtworkSettings.self, from: JSONEncoder().encode(edits))
        #expect(loaded.crop(for: first) == ArtworkCrop(scale: 0.8))
        #expect(loaded.crop(for: future) == ArtworkCrop(x: 0.1))
        #expect(loaded.crop(for: ArtworkSlot(.agent, .tv, "101")) == ArtworkCrop())
        #expect(loaded.crop(for: ArtworkSlot(.bangboo, .drawer, "101")) == ArtworkCrop())
        edits.crops[first.key] = nil
        #expect(edits.crop(for: first) == edits.crop(for: future))
    }

    @Test func galleryToListInterpolatesBothSavedPlacements() {
        let gallery = ArtworkSlot(.boss, .gallery, "boss")
        let list = ArtworkSlot(.boss, .list, "boss")
        let edits = ArtworkSettings(crops: [gallery.key: ArtworkCrop(scale: 2, x: -0.25), list.group: ArtworkCrop(y: 0.25)])
        #expect(edits.crop(for: gallery, progress: 0.5) == ArtworkCrop(scale: 1.5, x: -0.125, y: 0.125))
        #expect(edits.crop(for: gallery, progress: 1) == edits.crop(for: list))
    }
}
