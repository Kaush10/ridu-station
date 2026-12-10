import CoreGraphics
import SwiftUI
import Testing
@testable import StationDesignKit

struct KitGlassTileTests {
    private let rect = CGRect(x: 0, y: 0, width: 100, height: 100)

    @Test func theChamferStraightensTheTopTrailingCornerAsTheCutGrows() {
        let round = ChamferedRect(radius: 10).path(in: rect)
        let cut = ChamferedRect(radius: 10, cut: 12).path(in: rect)
        let nearCorner = CGPoint(x: 96.5, y: 3.5)
        #expect(round.contains(nearCorner))
        #expect(!cut.contains(nearCorner))
        #expect(!round.contains(CGPoint(x: 0.5, y: 0.5)))
        #expect(!cut.contains(CGPoint(x: 99.5, y: 99.5)))
        #expect(cut.contains(CGPoint(x: 50, y: 50)))
        #expect(cut.boundingRect.width == 100)
        #expect(cut.boundingRect.height == 100)
    }

    @Test func straightnessAndAnimatableDataFollowRadiusAndCut() {
        #expect(ChamferedRect(radius: 18).straightness == 0)
        #expect(ChamferedRect(radius: 10, cut: 5).straightness == 0.5)
        #expect(ChamferedRect(radius: 10, cut: 12).straightness == 1)
        #expect(ChamferedRect(radius: 0, cut: 4).straightness == 1)

        var shape = ChamferedRect(radius: 18)
        shape.animatableData = AnimatablePair(10, 12)
        #expect(shape.radius == 10)
        #expect(shape.cut == 12)
    }

    @Test func theGlassTileKeepsItsChromeMeasurements() {
        #expect(GlassTileMetric.width == 118)
        #expect(GlassTileMetric.height == 178)
        #expect(GlassTileMetric.plateInset == 4)
        #expect(GlassTileMetric.plateRadius == 14)
        #expect(GlassTileMetric.platePadding == EdgeInsets(top: 6, leading: 10, bottom: 7, trailing: 10))
        #expect(GlassTileMetric.disc == 26)
        #expect(GlassTileMetric.discIcon == 16)
        #expect(GlassTileMetric.discInset == 6)
        #expect(GlassTileMetric.edge == 2)
        #expect(GlassTileMetric.chip == 20)
        #expect(GlassTileMetric.chipRing == 1.5)
        #expect(GlassTileMetric.comingArt == 0.5)
        #expect(GlassTileMetric.comingDisc == 0.6)
    }
}
