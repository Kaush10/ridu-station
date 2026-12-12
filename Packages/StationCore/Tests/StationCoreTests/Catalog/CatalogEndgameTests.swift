import Foundation
import Testing
@testable import StationCore

struct CatalogEndgameTests {
    @Test func bossLookupPrefersCanonicalNamesThenTheFirstMatchingBoss() throws {
        let first = CatalogEndgame.Boss(name: "First", shortName: "Other - Boss", weaknesses: [.ice],
                                        aliases: ["Canonical - Boss", "Shared Name", "___"])
        let second = CatalogEndgame.Boss(name: "Canonical - Boss", shortName: "Shared Name", weaknesses: [.fire],
                                         aliases: ["Other - Boss"])
        let duplicate = CatalogEndgame.Boss(name: "Cánonical—Boss", weaknesses: [.ether])
        let catalog = CatalogEndgame(bosses: [first, second, duplicate], assaultLineups: [], shiyuWindows: [])
        let encoded = try JSONEncoder().encode(catalog)
        let json = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(Set(json.keys) == ["bosses", "assaultLineups", "shiyuWindows"])
        let decoded = try JSONDecoder().decode(CatalogEndgame.self, from: encoded)
        #expect(Set([catalog, decoded]).count == 1)

        for value in [catalog, decoded] {
            #expect(value.boss(named: "ＣÁＮＯＮＩＣＡＬ\t−\tＢＯＳＳ ")?.weaknesses == [.fire])
            #expect(value.boss(named: "  shared__name  ")?.name == "First")
            #expect(value.boss(named: " Other ‑ Boss ")?.name == "First")
            #expect(value.boss(named: " \t ")?.name == "First")
            #expect(value.boss(named: "Unknown") == nil)
        }

        let reordered = CatalogEndgame(bosses: [duplicate, second, first], assaultLineups: [], shiyuWindows: [])
        #expect(reordered.boss(named: "canonical - boss")?.weaknesses == [.ether])
        #expect(reordered.boss(named: "shared name")?.name == "Canonical - Boss")
        #expect(catalog.boss(named: "shared name")?.name == "First")
        #expect(Set([catalog, reordered]).count == 2)
        #expect(try JSONDecoder().decode(CatalogEndgame.self, from: Data("{}".utf8)) == .none)
    }
}
