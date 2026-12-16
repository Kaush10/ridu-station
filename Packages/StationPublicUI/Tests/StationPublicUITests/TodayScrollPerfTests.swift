import Foundation
import StationCore
import SwiftUI
import Testing
@testable import StationDesignKit
@testable import StationPublicUI

struct TodayScrollPerfTests {
    @Test(arguments: [393.0, 402.0, 440.0])
    func belowCheckInSlabsStayUnderCacheLimitAndShareCaps(phoneWidth: CGFloat) throws {
        let fullWidth = phoneWidth - 2 * PublicMetric.gutter
        let halfWidth = (fullWidth - 10) / 2
        let cache = PublicSurfaceRasterCache()
        let environment = EnvironmentValues()
        let sizes = [
            CGSize(width: fullWidth, height: 68),   // Needs you (1 row)
            CGSize(width: fullWidth, height: 136),  // Needs you (2 rows)
            CGSize(width: fullWidth, height: 204),  // Needs you (3 rows)
            CGSize(width: fullWidth, height: 210),  // Link slab
            CGSize(width: halfWidth, height: 145),  // Double drop
            CGSize(width: halfWidth, height: 145),  // Codes slab (reuses double drop)
        ]

        for size in sizes {
            let layers = TodaySurfaces.slabBacking.rasterLayers(in: size, scale: 3)
            _ = try #require(cache.image(for: layers.outer.surface, size: layers.outer.size, scale: 3, environment: environment))
            _ = try #require(cache.image(for: layers.inner.surface, size: layers.inner.size, scale: 3, environment: environment))
        }

        // 3-row Needs you and Link slab share the 9-slice inner cap; side-by-side Double drop & Codes share both caps.
        #expect(cache.counts.oversizedFallbacks == 0)
        #expect(cache.counts.hits >= 5)
    }

    @Test func checkInAndThisWeekWellsShareOneNineSliceCacheEntry() throws {
        let cache = PublicSurfaceRasterCache()
        let environment = EnvironmentValues()
        let outer = PublicSurface(shape: TodaySurfaces.well16.shape, paints: [],
                                  shadows: TodaySurfaces.well16.shadows.filter { !$0.inset })
        let inner = PublicSurface(shape: TodaySurfaces.well16.shape, paints: [],
                                  shadows: TodaySurfaces.well16.shadows.filter(\.inset))
        let far = CGSize(width: 4_096, height: 4_096)

        let checkInOuter = PublicSlabBacking.RasterLayer(surface: outer, size: far, radius: 16, scale: 3)
        let checkInInner = PublicSlabBacking.RasterLayer(surface: inner, size: far, radius: 16, scale: 3)
        let thisWeekOuter = PublicSlabBacking.RasterLayer(surface: outer, size: far, radius: 16, scale: 3)
        let thisWeekInner = PublicSlabBacking.RasterLayer(surface: inner, size: far, radius: 16, scale: 3)

        let firstOuter = try #require(cache.image(for: checkInOuter.surface, size: checkInOuter.size, scale: 3, environment: environment))
        let firstInner = try #require(cache.image(for: checkInInner.surface, size: checkInInner.size, scale: 3, environment: environment))
        #expect(cache.image(for: thisWeekOuter.surface, size: thisWeekOuter.size, scale: 3, environment: environment) === firstOuter)
        #expect(cache.image(for: thisWeekInner.surface, size: thisWeekInner.size, scale: 3, environment: environment) === firstInner)
        #expect(cache.counts.misses == 2)
        #expect(cache.counts.hits == 2)
        #expect(cache.counts.oversizedFallbacks == 0)
    }

    @Test func resolvedCodesCardMatchesEventsBoardAcrossEmptyLiveAndRedeemedStates() async throws {
        let calm = try await openScene(.todayCalm)
        let calmBoard = TodayBoard(calm.inputs)
        #expect(calmBoard.activeNow.codes == nil)
        #expect(TodayCodesCard.resolve(board: calmBoard, inputs: calm.inputs) == TodayCodesCard(EventsBoard.codes(calm.inputs)))
        #expect(TodayCodesCard.resolve(board: calmBoard, inputs: calm.inputs) == nil)

        let today = try await openScene(.today)
        let todayBoard = TodayBoard(today.inputs)
        let active = try #require(TodayCodesCard.resolve(board: todayBoard, inputs: today.inputs))
        #expect(active == TodayCodesCard(EventsBoard.codes(today.inputs)))

        today.redeemQueue.spacing = .zero
        await today.redeemQueue.runCeremony(codes: EventsBoard.codes(today.inputs).sendableEntries, version: nil, with: today)
        let settledBoard = TodayBoard(today.inputs)
        #expect(settledBoard.activeNow.codes == nil)
        let settled = try #require(TodayCodesCard.resolve(board: settledBoard, inputs: today.inputs))
        #expect(settled == TodayCodesCard(EventsBoard.codes(today.inputs)))
        #expect(settled.status == .done(redeemed: 1))
    }

    @Test func topDrawerTickersStayPausedWhileDrawerIsCompact() {
        #expect(!TodayInstrument.tickerIsLive(detent: .compact, history: false, hasActivity: true))
        #expect(!TodayInstrument.tickerIsLive(detent: .compact, history: true, hasActivity: true))
        #expect(!TodayInstrument.tickerIsLive(detent: .compact, history: false, hasActivity: false))
        #expect(TodayInstrument.tickerIsLive(detent: .medium, history: false, hasActivity: true))
        #expect(!TodayInstrument.tickerIsLive(detent: .medium, history: true, hasActivity: true))
        #expect(!TodayInstrument.tickerIsLive(detent: .expanded, history: false, hasActivity: true))
        #expect(TodayInstrument.tickerIsLive(detent: .expanded, history: true, hasActivity: true))
        #expect(TodayInstrument.tickerIsLive(detent: .expanded, history: false, hasActivity: false))
    }
}
