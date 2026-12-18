import Foundation
import Testing
@testable import StationPublicUI

struct ArtworkFramingTests {
    @Test func newAgentsInheritTheMeanTVPlacementAndChosenDrawerDefault() {
        let settings = ArtworkSettings.bundled
        let tv = settings.crops.filter { $0.key.hasPrefix("agent.tv/") }.values
        #expect(tv.count == 65)
        #expect(settings.crops.keys.filter { $0.hasPrefix("agent.drawer/") }.count == 25)
        let fallback = settings.crop(for: ArtworkSlot(.agent, .tv, "future"))
        for axis in [\ArtworkCrop.scale, \.x, \.y] {
            let mean = tv.reduce(CGFloat.zero) { $0 + $1[keyPath: axis] } / CGFloat(tv.count)
            #expect(abs(fallback[keyPath: axis] - mean) < 1e-14)
        }
        let drawer = ArtworkCrop(scale: 1.1701844643395496, x: -0.11083870986164382, y: 0.04253801489136988)
        #expect(settings.crop(for: ArtworkSlot(.agent, .drawer, "future")) == drawer)
        #expect(settings.crop(for: ArtworkSlot(.agent, .drawer, "1091")) == drawer)
        #expect(settings.crop(for: ArtworkSlot(.agent, .gallery, "1091")) == ArtworkCrop())
    }

    @Test func bangbooDefaultsAndExceptionsStayOnTheirOwnSurfaces() {
        let settings = ArtworkSettings.bundled
        #expect(settings.crops.keys.filter { $0.hasPrefix("bangboo.tv/") }.count == 16)
        let tv = ArtworkCrop(scale: 1.2890429365387024, x: -0.040934567297812106, y: 0.04760725027770464)
        #expect(settings.crop(for: ArtworkSlot(.bangboo, .tv, "future")) == tv)
        #expect(settings.crop(for: ArtworkSlot(.bangboo, .tv, "53001")).x == -0.00580384834356379)
        #expect(settings.crop(for: ArtworkSlot(.bangboo, .tv, "sleepwalkerboo")).x == -0.018058750304348094)
        #expect(settings.crop(for: ArtworkSlot(.bangboo, .tv, "agent gulliver")).x == -0.000901887559250067)
        let gallery = ArtworkSlot(.bangboo, .gallery, "agent gulliver")
        #expect(settings.crop(for: gallery).scale == 0.9818563035936714)
        #expect(settings.crop(for: ArtworkSlot(.bangboo, .gallery, "future")).scale == 0.7736035518144013)
        #expect(settings.crop(for: gallery, progress: 1) == ArtworkCrop())
        #expect(settings.crop(for: ArtworkSlot(.bangboo, .drawer, "53001")) == ArtworkCrop())
    }

    @Test func individualCropsReplaceAutomaticPlacementOnlyOnce() {
        let tv = ArtworkSlot(.agent, .tv, "1371")
        let drawer = ArtworkSlot(.agent, .drawer, "1411")
        let selected = ArtworkCrop(scale: 1.1442643995832547, x: -0.10846580347330964, y: 0.17576265039512953)
        #expect(ArtworkSettings.bundled.crop(for: tv) == selected)
        #expect(ArtworkSettings.bundled.crop(for: drawer) == ArtworkCrop(
            scale: 1.418382314565495, x: -0.09446153119236475, y: 0.025037541898304542))
        var lab = ArtworkSettings(crops: [tv.group: ArtworkCrop(scale: 1.75)])
        #expect(lab.crop(for: tv, defaults: .bundled) == selected)
        #expect(lab.crop(for: ArtworkSlot(.agent, .tv, "future"), defaults: .bundled).scale == 1.75)
        lab.crops[tv.key] = ArtworkCrop(scale: 1.25)
        #expect(lab.crop(for: tv, defaults: .bundled) == ArtworkCrop(scale: 1.25))
        lab.crops[tv.key] = nil
        #expect(lab.crop(for: tv, defaults: .bundled) == selected)
    }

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
