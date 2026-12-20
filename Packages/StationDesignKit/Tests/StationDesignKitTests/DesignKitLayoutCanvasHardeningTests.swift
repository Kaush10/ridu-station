import Foundation
import SwiftUI
import Testing
@testable import StationDesignKit

@MainActor
struct DesignKitLayoutCanvasHardeningTests {
    private typealias Framed = PublicFramedImage<EmptyView>
    private typealias Activity = VisibleActivity<EmptyView>
    private let nonFinite: [CGFloat] = [.nan, .infinity, -.infinity]
    private let tile = CGSize(width: 60, height: 24)

    private var malformedFrames: [CGRect] {
        var frames: [CGRect] = [.null, .infinite]
        for bad in nonFinite {
            frames.append(CGRect(x: bad, y: 0, width: 10, height: 10))
            frames.append(CGRect(x: 0, y: bad, width: 10, height: 10))
            frames.append(CGRect(x: 0, y: 0, width: bad, height: 10))
            frames.append(CGRect(x: 0, y: 0, width: 10, height: bad))
        }
        return frames
    }

    @Test func flowUsesMeasuredWidthOnlyForMissingOrNonFiniteProposals() {
        let flow = PublicFlowLayout(spacing: 6, lineSpacing: 3)
        let items = [tile, CGSize(width: 30, height: 18)]
        func measure(_ width: CGFloat?) -> CGSize {
            flow.measuredSize(proposal: ProposedViewSize(width: width, height: nil), sizes: items)
        }
        #expect(measure(nil) == CGSize(width: 96, height: 24))
        #expect(measure(.infinity) == measure(nil))
        #expect(measure(.nan) == CGSize(width: 60, height: 45))
        #expect(measure(-.infinity) == measure(.nan))
        #expect(measure(-1) == CGSize(width: 0, height: 45))
        #expect(measure(95) == CGSize(width: 95, height: 45))
        #expect(measure(100) == CGSize(width: 100, height: 24))
        #expect(flow.measuredSize(proposal: .infinity, sizes: []) == .zero)
    }

    @Test func flowSanitizesEachDimensionAndBothGaps() {
        for bad in nonFinite + [-1] {
            let items = [CGSize(width: bad, height: 10), CGSize(width: 20, height: bad), tile]
            let rows = PublicFlowLayout.rows(fitting: items, in: 80, spacing: bad)
            #expect(rows == [PublicFlowLayout.Row(indices: [0, 1, 2], width: 80, height: 24)])
            let flow = PublicFlowLayout(spacing: bad)
            #expect(flow.measuredSize(proposal: .zero, sizes: items) == CGSize(width: 0, height: 34))
        }
        let huge = CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        let measured = PublicFlowLayout().measuredSize(proposal: .infinity, sizes: [huge, huge])
        #expect(measured == huge)
    }

    @Test func historyPadsOnTheLeftAndKeepsOnlyTheLatestTenSlots() {
        typealias Day = PublicHeadTodayStatus.Day
        let empty = Array(repeating: Day.unobserved, count: 10)
        #expect(PublicHeadHistoryCanvas(days: []).slots == empty)
        let recent: [Day] = [.partial, .milestone, .inProgress]
        let ten = Array(repeating: Day.full, count: 7) + recent
        #expect(PublicHeadHistoryCanvas(days: recent).slots == Array(empty.prefix(7)) + recent)
        #expect(PublicHeadHistoryCanvas(days: ten).slots == ten)
        #expect(PublicHeadHistoryCanvas(days: empty + ten).slots == ten)
    }

    @Test func invalidCanvasDimensionsNeverReachDrawingOrHitTesting() {
        let box = CGRect(origin: .zero, size: tile)
        for bad in nonFinite + [0, -1] {
            for size in [CGSize(width: bad, height: 24), CGSize(width: 60, height: bad)] {
                #expect(PublicHeadFlameGlyph.scale(in: size) == nil)
                #expect(PublicHeadTodayGlyph.scale(toFit: box, in: size) == nil)
                #expect(BatteryChamberGlyph.scale(in: size) == nil)
                #expect(ShutterPlate.grain(in: size).isEmpty)
                #expect(!Activity.intersectsViewport(nil, size: size))
                #expect(!Activity.intersectsViewport(box, size: size))
                #expect(Framed.canvas(size, scale: 2) == nil)
            }
            #expect(ShiyuMark("A", size: bad).size == 0)
            #expect(AssaultMedallion(size: bad).size == 0)
        }
    }

    @Test func glyphsRespectStrokeHeightAndOriginalDrawingUnits() {
        let line: CGFloat = 2.6 * 9 / 22
        for height in [line / 2, line] {
            #expect(PublicHeadFlameGlyph.scale(in: CGSize(width: 6.5, height: height)) == nil)
        }
        let flame = CGSize(width: 6.5, height: 9)
        #expect(PublicHeadFlameGlyph.scale(in: flame) == (9 - line) / 8.8)
        let box = CGRect(x: 5, y: 1, width: 14, height: 22)
        let glyph = CGSize(width: 6, height: 9)
        #expect(PublicHeadTodayGlyph.scale(toFit: box, in: glyph) == CGFloat(9) / 22)
        #expect(BatteryChamberGlyph.scale(in: tile) == CGSize(width: 2.5, height: 1))
        #expect(ShiyuMark("S").size == 20)
        #expect(AssaultMedallion().size == 14)
        #expect(!AssaultSeal().path(in: box).isEmpty)
    }

    @Test func drawingAndPlacementRejectInvalidRectsIncludingStoredNegativeDimensions() {
        let face = ShutterFace(radius: 10, travel: 2, recess: 0)
        let empty: [CGRect] = [.zero, CGRect(x: 0, y: 0, width: 0, height: 10),
                               CGRect(x: 0, y: 0, width: 10, height: 0),
                               CGRect(x: 5, y: 5, width: -4, height: 10),
                               CGRect(x: 5, y: 5, width: 10, height: -4)]
        for rect in malformedFrames + empty {
            #expect(face.path(in: rect).isEmpty)
            #expect(AssaultSeal().path(in: rect).isEmpty)
            #expect(PublicHeadTodayGlyph.scale(toFit: rect, in: tile) == nil)
            #expect(!Activity.intersectsViewport(rect, size: tile))
            #expect(Framed.placement(rect) == nil)
            #expect(Framed.placement(rect, scale: 2) == nil)
        }
    }

    @Test func shutterKeepsTheOriginalInsetsAndGrainSpacing() {
        let rect = CGRect(origin: .zero, size: tile)
        let face = ShutterFace(radius: 10, travel: 2, recess: 0)
        #expect(face.path(in: rect).boundingRect == rect.insetBy(dx: 0, dy: 1))
        #expect(face.inset(by: 1).path(in: rect).boundingRect == rect.insetBy(dx: 1, dy: 2))
        #expect(face.inset(by: 11).path(in: rect).isEmpty)
        #expect(face.inset(by: 40).path(in: rect).isEmpty)
        #expect(face.inset(by: .nan).path(in: rect).isEmpty)
        let grain = ShutterPlate.grain(in: tile)
        #expect(grain.boundingRect == CGRect(x: 0, y: 0, width: 60, height: 23))
        let tall = CGSize(width: 40, height: CGFloat.greatestFiniteMagnitude)
        #expect(ShutterPlate.grain(in: tall).boundingRect.maxY == CGFloat(2 * PublicDraw.maxStripeCount - 1))
    }

    @Test func shutterStopsKeepOnlyTheLowRGBBytesAndPreserveLocations() {
        let colors = [0x123456, -1, 0xAB123456, Int.min, Int.max]
        let positions: [CGFloat] = [0, 0.2, 0.5, 0.7, 1]
        let stops = colors.shutterStops(positions)
        #expect(stops.map(\.location) == positions)
        let expected: [UInt32] = [0x123456FF, 0xFFFFFFFF, 0x123456FF, 0x000000FF, 0xFFFFFFFF]
        #expect(stops.map(\.color) == expected.map { Color(rgba: $0) })
    }

    @Test func invalidSheetReportsCannotDismissTheDrawerOrChangeItsCounters() {
        let half = CGRect(x: 0, y: 500, width: 320, height: 200)
        var state = StationOverhang(sheetFrame: half, half: 200, large: 600)
        let original = state
        for frame in malformedFrames {
            let animated = state.report(frame)
            #expect(!animated)
            #expect(state == original)
        }
        let drag = CGRect(x: 0, y: 300, width: 320, height: 400)
        _ = state.report(drag)
        #expect(state.sheetFrame == drag)
        #expect(state.progress == 0.5)
        #expect(state.reports == 1)
        _ = state.report(half.offsetBy(dx: 0, dy: 200))
        #expect(state.left)
        let dismissed = state
        _ = state.report(.null)
        #expect(state == dismissed)
        _ = state.report(half)
        #expect(!state.left)
    }

    @Test func invalidMeasurementsFallBackToTheLandedStopAndDockSaturates() {
        for bad in nonFinite {
            #expect(StationOverhang.progress(height: bad, half: 200, large: 600) == nil)
            #expect(StationOverhang.progress(height: 400, half: bad, large: 600) == nil)
            #expect(StationOverhang.progress(height: 400, half: 200, large: bad) == nil)
            let expected: CGFloat = bad == .infinity ? 1 : 0
            #expect(StationOverhang.dock(progress: bad) == expected)
            #expect(StationOverhang.shown(bad, reduceMotion: false) == expected)
            #expect(StationOverhang.shown(bad, reduceMotion: true) == expected)
        }
        let frame = CGRect(origin: .zero, size: tile)
        let state = StationOverhang(sheetFrame: frame, half: 10, large: .infinity, landed: .large)
        #expect(state.progress == 1)
        #expect(StationOverhang.progress(height: 200, half: 200, large: 201) == nil)
        #expect(StationOverhang.dock(progress: .greatestFiniteMagnitude) == 1)
        #expect(StationOverhang.shown(0.49, reduceMotion: false) == 0.49)
        #expect(StationOverhang.shown(0.49, reduceMotion: true) == 0)
        #expect(StationOverhang.shown(0.5, reduceMotion: true) == 1)
    }

    @Test func backupDiscardsInvalidDurationsAndKeepsTheTwoDayThreshold() {
        typealias Backup = BatteryChamberReading.Backup
        for seconds in [Double.nan, Double.infinity, -Double.infinity, -1, 0] {
            let backup = Backup(secondsSinceFull: seconds, gainedSinceCap: .max)
            #expect(backup.secondsSinceFull == 0)
            #expect(backup.gainedSinceCap == Backup.capacity)
            #expect(BatteryChamberReading(cappedWith: backup).state == .cobalt)
        }
        let normal = Backup(secondsSinceFull: 172_800.5, gainedSinceCap: 42)
        #expect(normal.secondsSinceFull == 172_800.5)
        #expect(normal.gainedSinceCap == 42)
        #expect(BatteryChamberReading(cappedWith: normal).state == .crimson)
    }

    @Test func liveAndCachedArtAllowNegativeOffsetsButRequireUsablePixels() throws {
        let crop = CGRect(x: -12, y: -3.5, width: 84, height: 31)
        #expect(Framed.placement(nil) == nil)
        #expect(Framed.placement(crop) == crop)
        #expect(Framed.placement(crop, scale: 2) == CGRect(x: -24, y: -7, width: 168, height: 62))
        let canvas = try #require(Framed.canvas(tile, scale: 2))
        #expect(canvas.width == 120 && canvas.height == 48)
        for bad in nonFinite + [0, -1] {
            #expect(Framed.placement(crop, scale: bad) == nil)
            #expect(Framed.canvas(tile, scale: bad) == nil)
        }
        #expect(Framed.placement(crop, scale: .greatestFiniteMagnitude) == nil)
        #expect(Activity.intersectsViewport(nil, size: tile))
        #expect(Activity.intersectsViewport(crop, size: tile))
        #expect(!Activity.intersectsViewport(crop.offsetBy(dx: 72, dy: 0), size: tile))
    }

    @Test func velocityRejectsJitterAndInvalidSamplesAndClampsBothDirections() {
        func speed(_ distance: CGFloat, _ dt: TimeInterval) -> CGFloat {
            var pull = HeadPullSamples()
            pull.record(y: 0, time: 0)
            pull.record(y: distance, time: dt)
            return pull.velocity(at: dt)
        }
        #expect(HeadPullSamples().velocity(at: 0) == 0)
        for dt in [Double.nan, Double.infinity, -Double.infinity, -0.01, 0, 1e-7, 0.003999] {
            #expect(speed(1, dt) == 0)
        }
        for bad in nonFinite {
            #expect(speed(bad, 0.05) == 0)
        }
        #expect(speed(4, 0.004) == 1_000)
        #expect(speed(-30, 0.05) == -600)
        #expect(speed(1000, 0.01) == 20_000)
        #expect(speed(-1000, 0.01) == -20_000)
        #expect(speed(.greatestFiniteMagnitude, 0.01) == 20_000)
    }

    @Test func velocityUsesOnlyTheLastTenthOfASecondAndAtMost32Samples() {
        var pull = HeadPullSamples()
        pull.record(y: -100, time: 0)
        pull.record(y: 10, time: 0.05)
        pull.record(y: 20, time: 0.1)
        #expect(pull.velocity(at: 0.1) == 1_200)
        #expect(pull.velocity(at: 0.12) == 200)
        #expect(pull.velocity(at: 0.25) == 0)
        for i in 0..<100 {
            pull.record(y: CGFloat(i), time: 1 + Double(i) / 1_000)
        }
        #expect(pull.samples.count == 32)
        #expect(pull.samples.first?.y == 68)
        #expect(pull.samples.last?.y == 99)
        #expect(abs(pull.velocity(at: 1.1) - 1_000) < 0.001)
    }
}
