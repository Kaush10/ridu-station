import SwiftUI
import Testing
@testable import StationDesignKit

struct DrawerPerformanceTests {
    @Test func scanlineTilesRespectFractionalDisplayScale() throws {
        let standard = try #require(GameDrawerGround.scanlineTile(scale: 2))
        let scaled = try #require(GameDrawerGround.scanlineTile(scale: 2.004))
        #expect(standard.width == 128)
        #expect(scaled.width == 129)
    }

    @Observable final class Drag {
        var height: CGFloat = 340
        var reports: [CGRect] = []
    }

    private struct MovingSheet<Sheet: View>: View {
        let drag: Drag
        @ViewBuilder let sheet: Sheet

        var body: some View {
            sheet
                .frame(width: 402, height: drag.height)
                .frame(width: 402, height: 820, alignment: .bottom)
        }
    }

    @Test func heroDrawerTracksEveryFrame() {
        let drag = Drag()
        let renderer = ImageRenderer(content: MovingSheet(drag: drag) {
            StationDrawer(.heroPeek, layout: .plain, heroHeight: 322,
                          overhang: Binding(get: { StationOverhang() }, set: { position in
                              if let frame = position.sheetFrame { drag.reports.append(frame) }
                          })) {
                Text("Detail").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        })
        renderer.render { _, _ in }
        drag.reports.removeAll()
        let time = ContinuousClock().measure {
            for step in 1...120 {
                drag.height = 340 + CGFloat(step) * 3
                renderer.render { _, _ in }
            }
        }
        let expected = (1...120).map { step in
            CGRect(x: 0, y: 480 - 3 * step, width: 402, height: 340 + 3 * step)
        }
        #expect(drag.reports == expected)
        print("BENCH heroDrawer 120 layout updates in \(time)")
    }
}
