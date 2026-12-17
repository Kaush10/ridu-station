#if RIDU_PAID_PASS && os(iOS)
import Testing
@testable import StationPublicUI

struct StationIconArtTests {
    @Test func tilesUseTheSmallestSufficientBundledArtwork() {
        let icon = StationIcon(id: "Station04", name: "Alley Cat", light: 0, dark: 0)
        #expect(icon.artwork(side: 44) == "Station04Tile")
        #expect(icon.artwork(side: 60) == "Station04Tile")
        #expect(icon.artwork(side: 118) == "Station04Strip")
        #expect(icon.artwork(side: 296) == "Station04Preview")
    }
}
#endif
