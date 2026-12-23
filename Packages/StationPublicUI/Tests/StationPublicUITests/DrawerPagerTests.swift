#if os(iOS)
import StationDesignKit
import SwiftUI
import Testing
@testable import StationPublicUI

struct DrawerPagerTests {
    /// Why anything that loops on a drawer page reads `gradeLightVisible` as well as its scroll visibility.
    @Test func aPageParkedOffScreenStillLooksVisibleToItsOwnScrollView() async throws {
        var reports: [Int: Bool] = [:]
        let pager = DrawerPager(items: [1, 2], selection: .constant(1), title: { "\($0)" }, symbol: { _ in "circle" },
                                detail: { _ in "" }, identifier: "parked", height: { _, _ in 100 },
                                screen: { _ in Color.clear }, page: { item, _ in
            ScrollView {
                Color.white.frame(height: 80)
                    .onScrollVisibilityChange(threshold: 0.01) { reports[item] = $0 }
            }
        })
        let window = makeHostedWindow(rootView: pager.environment(\.stationDrawerLandedLarge, true),
                                      size: CGSize(width: 402, height: 874))
        defer { window.isHidden = true }
        try await settleHosting(window)

        #expect(reports == [1: true, 2: true])
    }
}
#endif
