import CoreGraphics
import Foundation
import SwiftUI
import Testing
@testable import StationDesignKit

struct DesignKitCrashSafetyTests {
    private func sampleMonths() -> [ActivityMonth] {
        let day = ActivityDay(id: "d1", level: .full)
        let week: [ActivityDay?] = [day, nil, day, nil, nil, nil, nil]
        return [
            ActivityMonth(name: "Sep", columns: Array(repeating: week, count: 4)),
            ActivityMonth(name: "Oct", columns: Array(repeating: week, count: 5)),
        ]
    }

    @Test(arguments: [CGFloat.infinity, -CGFloat.infinity, CGFloat.nan, 0, -50, CGFloat.greatestFiniteMagnitude])
    func activityGridGeometryHandlesNonFiniteAndExtremeWidths(width: CGFloat) {
        let months = sampleMonths()
        for style in [ActivityGrid.Style.strip, .calendar] {
            let geometry = ActivityGridGeometry(months: months, style: style, width: width)
            #expect(geometry.height.isFinite)
            #expect(geometry.height > 0)
            for row in geometry.rows {
                #expect(row.y.isFinite)
                for block in row.blocks {
                    #expect(block.x.isFinite)
                    #expect(months.indices.contains(block.month))
                    #expect(block.columns.lowerBound >= 0)
                    #expect(block.columns.upperBound <= months[block.month].columns.count)
                }
            }
        }
    }

    @Test func activityGridHitTestingRejectsNonFiniteAndExtremePoints() {
        let geometry = ActivityGridGeometry(months: sampleMonths(), style: .strip, width: 220)
        let points = [
            CGPoint(x: CGFloat.nan, y: 81),
            CGPoint(x: 77, y: CGFloat.nan),
            CGPoint(x: CGFloat.infinity, y: 81),
            CGPoint(x: 77, y: -CGFloat.infinity),
            CGPoint(x: 1e30, y: 81),
            CGPoint(x: 77, y: 1e30),
            CGPoint(x: -1e30, y: -1e30),
            CGPoint(x: CGFloat.greatestFiniteMagnitude, y: CGFloat.greatestFiniteMagnitude),
        ]
        for point in points {
            #expect(geometry.cell(at: point) == nil)
        }
    }

    @Test func activityGridFlatGradientGuardsEmptyStopsDuplicatePositionsAndNonFiniteDepth() {
        #expect(ActivityGridCanvas.flat([], at: 0.5) == .solid(PublicColor.lampOff))

        let duplicate: [(UInt32, Double)] = [(0x112233FF, 0.5), (0x445566FF, 0.5)]
        #expect(ActivityGridCanvas.flat(duplicate, at: 0.5) == .solid(Color(rgba: 0x112233FF)))

        let duplicateMiddle: [(UInt32, Double)] = [(0x112233FF, 0), (0x445566FF, 0.5), (0x778899FF, 0.5), (0xAABBCCFF, 1)]
        let resolved = ActivityGridCanvas.flat(duplicateMiddle, at: 0.5)
        if case .solid(let color) = resolved {
            let rgba = color.resolve(in: EnvironmentValues())
            #expect(rgba.red.isFinite && rgba.green.isFinite && rgba.blue.isFinite && rgba.opacity.isFinite)
        } else {
            Issue.record("expected solid paint")
        }

        let nanStop: [(UInt32, Double)] = [(0x112233FF, 0), (0x445566FF, .nan), (0x778899FF, 0.5), (0xAABBCCFF, 1)]
        #expect(ActivityGridCanvas.flat(nanStop, at: 0.4) == .solid(Color(rgba: 0x778899FF)))

        let ramp: [(UInt32, Double)] = [(0x4BEA6CFF, 0), (0x1FDC4AFF, 0.35), (0x18B93DFF, 1)]
        #expect(ActivityGridCanvas.flat(ramp, at: .nan) == .solid(Color(rgba: 0x4BEA6CFF)))
        #expect(ActivityGridCanvas.flat(ramp, at: -.infinity) == .solid(Color(rgba: 0x4BEA6CFF)))
        #expect(ActivityGridCanvas.flat(ramp, at: .infinity) == .solid(Color(rgba: 0x18B93DFF)))
        #expect(ActivityGridCanvas.flat(ramp, at: -0.5) == .solid(Color(rgba: 0x4BEA6CFF)))
        #expect(ActivityGridCanvas.flat(ramp, at: 1.5) == .solid(Color(rgba: 0x18B93DFF)))
    }

    @Test func activityGridCanvasIgnoresWeekdayEntriesBeyondSeven() throws {
        let oversizedWeek: [ActivityDay?] = (0..<10).map { index in
            ActivityDay(id: "day-\(index)", level: index.isMultiple(of: 2) ? .full : .partial, milestone: index == 8)
        }
        let months = [ActivityMonth(name: "Nov", columns: [oversizedWeek])]
        let canvas = ActivityGridCanvas(months: months, style: .strip, selection: "day-8")
            .frame(width: 200, height: 160)
        let renderer = ImageRenderer(content: canvas)
        renderer.scale = 1
        let image = try #require(renderer.cgImage)
        #expect(image.width > 0 && image.height > 0)
    }

    @Test func publicDrawStripesCapsIterationsAndRejectsDegenerateInputs() {
        let rect = CGRect(x: 0, y: 0, width: 100, height: 30)
        #expect(PublicDraw.stripeBands(angle: 180, from: 0, to: 1, period: 0, in: rect).isEmpty)
        #expect(PublicDraw.stripeBands(angle: 180, from: 0, to: 1, period: -3, in: rect).isEmpty)
        #expect(PublicDraw.stripeBands(angle: 180, from: 0, to: 1, period: .nan, in: rect).isEmpty)
        #expect(PublicDraw.stripeBands(angle: 180, from: 0, to: 1, period: .infinity, in: rect).isEmpty)
        #expect(PublicDraw.stripeBands(angle: .nan, from: 0, to: 1, period: 3, in: rect).isEmpty)
        #expect(PublicDraw.stripeBands(angle: 180, from: 2, to: 1, period: 3, in: rect).isEmpty)
        #expect(PublicDraw.stripeBands(angle: 180, from: 0, to: 1, period: 3, in: .zero).isEmpty)
        #expect(PublicDraw.stripeBands(angle: 180, from: 0, to: 1, period: 3, in: .infinite).isEmpty)
        #expect(PublicDraw.stripeBands(angle: 180, from: 0, to: 1, period: 3, in: CGRect(x: CGFloat.nan, y: 0, width: 100, height: 30)).isEmpty)
        #expect(PublicDraw.stripeBands(angle: 180, from: 0, to: 1, period: 3, in: CGRect(x: 0, y: 0, width: -10, height: 30)).isEmpty)

        func subpathCount(_ path: Path) -> Int {
            var count = 0
            path.forEach { element in
                if case .move = element { count += 1 }
            }
            return count
        }

        let normal = PublicDraw.stripeBands(angle: 180, from: 0, to: 1, period: 3,
                                            in: CGRect(x: 0, y: 0, width: 100, height: 29))
        #expect(subpathCount(normal) == 10)

        let tiny = PublicDraw.stripeBands(angle: 180, from: 0, to: 1e-13, period: 1e-12, in: rect)
        #expect(subpathCount(tiny) == PublicDraw.maxStripeCount)

        let subnormal = PublicDraw.stripeBands(angle: 180, from: 0, to: 1, period: .leastNonzeroMagnitude, in: rect)
        #expect(subpathCount(subnormal) <= PublicDraw.maxStripeCount)
    }

    @Test func publicDrawGlintStopsAndShapesRejectNonFiniteInputs() {
        #expect(PublicDraw.glintStops(center: .nan, unit: 20, length: 50).isEmpty)
        #expect(PublicDraw.glintStops(center: 10, unit: .nan, length: 50).isEmpty)
        #expect(PublicDraw.glintStops(center: 10, unit: -1, length: 50).isEmpty)
        #expect(PublicDraw.glintStops(center: 10, unit: 20, length: 0).isEmpty)
        #expect(PublicDraw.glintStops(center: 10, unit: 20, length: -5).isEmpty)
        #expect(PublicDraw.glintStops(center: 10, unit: 20, length: .infinity).isEmpty)
        #expect(PublicDraw.glintStops(center: 10, unit: 20, length: .nan).isEmpty)

        let extreme = PublicDraw.glintStops(center: 1e308, unit: 20, length: 1e-308)
        #expect(!extreme.isEmpty)
        #expect(extreme.allSatisfy { $0.location.isFinite && (0...1).contains($0.location) })

        let nanRadiusPath = PublicShape.rounded(.nan).path(in: CGRect(x: 0, y: 0, width: 40, height: 20))
        #expect(!nanRadiusPath.isEmpty)
        #expect(nanRadiusPath.boundingRect.width == 40 && nanRadiusPath.boundingRect.height == 20)
        #expect(PublicShape.rounded(8).path(in: CGRect(x: CGFloat.nan, y: 0, width: 40, height: 20)).isEmpty)
        #expect(PublicShape.rounded(8).path(in: CGRect(x: 0, y: 0, width: -10, height: 20)).isEmpty)
        #expect(PublicShape.rounded(8).path(in: CGRect(x: 0, y: 0, width: 40, height: 20), grow: .nan).isEmpty)

        let line = PublicDraw.gradientLine(angle: .nan, in: CGRect(x: 0, y: 0, width: 40, height: 20))
        #expect(line.start == .zero && line.end == .zero)
        #expect(PublicShadow.outer(.nan, 0, .infinity, 0, 0x000000FF).reach == 0)
    }

    @Test func cellMeterReadingAvoidsIntegerOverflowAndNarrowWidthsAvoidNegativeCells() {
        let nearMax = CellMeterReading(value: Int.max - 1, capacity: Int.max)
        #expect(nearMax.lit == 15 && !nearMax.capped)

        let atMax = CellMeterReading(value: Int.max, capacity: Int.max)
        #expect(atMax.lit == 16 && atMax.capped)

        let halfMax = CellMeterReading(value: Int.max / 2, capacity: Int.max)
        #expect(halfMax.lit == 7 && !halfMax.capped)

        let oneSixteenth = CellMeterReading(value: Int.max / 16 + 1, capacity: Int.max)
        #expect(oneSixteenth.lit == 1 && !oneSixteenth.capped)

        let negativeMin = CellMeterReading(value: Int.min, capacity: 240)
        #expect(negativeMin.lit == 0 && !negativeMin.capped)

        let zeroCapacity = CellMeterReading(value: 100, capacity: 0)
        #expect(zeroCapacity.lit == 0 && !zeroCapacity.capped)

        let negativeCapacity = CellMeterReading(value: 100, capacity: -10)
        #expect(negativeCapacity.lit == 0 && !negativeCapacity.capped)

        #expect(CellMeter.cellWidth(for: 0) == nil)
        #expect(CellMeter.cellWidth(for: 59) == nil)
        #expect(CellMeter.cellWidth(for: 60) == nil)
        #expect(CellMeter.cellWidth(for: -10) == nil)
        #expect(CellMeter.cellWidth(for: .nan) == nil)
        #expect(CellMeter.cellWidth(for: .infinity) == nil)
        #expect(CellMeter.cellWidth(for: 220) == 10)

        let narrowTrack = PublicBar.track(in: CGSize(width: CGFloat.nan, height: 4))
        #expect(narrowTrack.width == 0 && narrowTrack.height == 0)
    }

    @Test func publicHeadEventsStatusAvoidsIntegerOverflowAndNegativeCounts() {
        let maxBoth = PublicHeadEventsStatus(toClaim: Int.max, claimed: Int.max, versionTag: nil, accessibilitySummary: "")
        #expect(maxBoth.totalCells == 8)
        #expect(maxBoth.litCells == 4)

        let maxUnclaimed = PublicHeadEventsStatus(toClaim: Int.max, claimed: 1, versionTag: nil, accessibilitySummary: "")
        #expect(maxUnclaimed.totalCells == 8)
        #expect(maxUnclaimed.litCells == 0)

        let maxClaimed = PublicHeadEventsStatus(toClaim: 1, claimed: Int.max, versionTag: nil, accessibilitySummary: "")
        #expect(maxClaimed.totalCells == 8)
        #expect(maxClaimed.litCells == 8)

        let negative = PublicHeadEventsStatus(toClaim: -5, claimed: -3, versionTag: nil, accessibilitySummary: "")
        #expect(negative.toClaim == 0 && negative.claimed == 0)
        #expect(negative.totalCells == 0 && negative.litCells == 0)

        let small = PublicHeadEventsStatus(toClaim: 3, claimed: 2, versionTag: nil, accessibilitySummary: "")
        #expect(small.totalCells == 5 && small.litCells == 2)

        let scaled = PublicHeadEventsStatus(toClaim: 4, claimed: 8, versionTag: nil, accessibilitySummary: "")
        #expect(scaled.totalCells == 8 && scaled.litCells == 5)
    }

    @Test func chamferedRectHandlesDegenerateRectsAndNonFiniteParameters() {
        let degenerateRects = [
            CGRect.zero,
            CGRect.null,
            CGRect.infinite,
            CGRect(x: 0, y: 0, width: -10, height: 50),
            CGRect(x: 0, y: 0, width: 50, height: -10),
            CGRect(x: CGFloat.nan, y: 0, width: 50, height: 50),
            CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 50),
            CGRect(x: CGFloat.greatestFiniteMagnitude, y: 0, width: CGFloat.greatestFiniteMagnitude, height: 50),
        ]
        for rect in degenerateRects {
            #expect(ChamferedRect(radius: 10, cut: 8).path(in: rect).isEmpty)
        }

        #expect(ChamferedRect(radius: .nan, cut: .nan).straightness == 0)
        #expect(ChamferedRect(radius: .infinity, cut: .infinity).straightness == 0)
        #expect(ChamferedRect(radius: .nan, cut: 8).straightness == 1)
        #expect(ChamferedRect(radius: -5, cut: -2).straightness == 0)
        #expect(ChamferedRect(radius: 1e-308, cut: 1e308).straightness == 1)

        let shapes = [
            ChamferedRect(radius: .nan, cut: .nan),
            ChamferedRect(radius: .infinity, cut: .infinity),
            ChamferedRect(radius: .nan, cut: 12),
            ChamferedRect(radius: 10, cut: .nan),
            ChamferedRect(radius: -10, cut: -5),
        ]
        let box = CGRect(x: 0, y: 0, width: 100, height: 100)
        for shape in shapes {
            let path = shape.path(in: box)
            #expect(!path.isEmpty)
            #expect(path.boundingRect.width == 100 && path.boundingRect.height == 100)
            path.forEach { element in
                switch element {
                case .move(to: let p), .line(to: let p):
                    #expect(p.x.isFinite && p.y.isFinite)
                case .quadCurve(to: let p, control: let c):
                    #expect(p.x.isFinite && p.y.isFinite && c.x.isFinite && c.y.isFinite)
                case .curve(to: let p, control1: let c1, control2: let c2):
                    #expect(p.x.isFinite && p.y.isFinite && c1.x.isFinite && c1.y.isFinite && c2.x.isFinite && c2.y.isFinite)
                case .closeSubpath:
                    break
                }
            }
        }
    }
}
