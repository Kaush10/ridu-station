import Foundation
import Testing
import StationCore

struct PublishedCatalogTests {
    @Test func freshInstallHasOfflineBossIntel() throws {
        let boss = try #require(PublicCatalog.bundled.endgame.boss(named: "Kusarikku"))
        #expect(boss.weaknesses == [.fire, .electric])
        #expect(PublicCatalog.defaultOTAURL.absoluteString ==
                "https://raw.githubusercontent.com/Kaush10/ridu-station/catalog-data/catalog.json")
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["RIDU_VALIDATE_CATALOG_PATH"] != nil))
    func publishedCatalogDecodes() throws {
        let path = try #require(ProcessInfo.processInfo.environment["RIDU_VALIDATE_CATALOG_PATH"])
        let catalog = try PublicCatalog.decode(Data(contentsOf: URL(filePath: path)))
        let bundled = PublicCatalog.bundled
        #expect(catalog.generatedAt >= bundled.generatedAt)
        #expect(catalog.agents == bundled.agents)
        #expect(catalog.wEngines == bundled.wEngines)
        #expect(catalog.bangboos == bundled.bangboos)
        #expect(catalog.discSets == bundled.discSets)
        #expect(!catalog.endgame.bosses.isEmpty)
    }
}
