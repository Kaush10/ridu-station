import Foundation
import Testing
@testable import StationCore

struct BossShowcaseTests {
    private let now = Date(timeIntervalSince1970: 100)

    @Test func recordsStarsFromThePlayersTrialAndAdversityRuns() throws {
        let uid = StoreFixtures.uid
        let old = AssaultCycle(id: 1, opens: now, closes: now, stars: 9, score: 20_001,
                               runs: [.init(boss: "Typhon Destroyer", stars: 0, score: 20_001)])
        let recent = AssaultCycle(id: 2, opens: now.addingTimeInterval(1), closes: now, stars: 9, score: 42_500,
                                  runs: [.init(boss: "Autonomous Assault Unit - Typhon Destroyer", stars: 3, score: 2_500)],
                                  hasHard: true, hardChallenges: [.init(boss: "Typhon Destroyer", stars: 1, score: 40_000)])
        var archive = EndgameArchive()
        archive.recordAssaultRead([old, recent], for: uid, readAt: now)
        archive.recordAssaultRead([old], for: StoreFixtures.otherUID, readAt: now)

        let bosses = BossShowcase.project(catalog: .bundled, archive: archive, uid: uid)
        let typhon = try #require(bosses.first { $0.name == "Autonomous Assault Unit - Typhon Destroyer" })
        #expect(bosses.filter { $0.name.contains("Typhon Destroyer") }.count == 1)
        #expect(typhon.runs.map(\.cycleID) == [2, 2, 1])
        #expect(typhon.runs.map(\.mode) == [.trial, .adversity, .trial])
        #expect(typhon.runs.map(\.score) == [2_500, 40_000, 20_001])
        #expect(typhon.runs.map(\.stars) == [3, 1, 0])
        #expect(BossShowcase.project(catalog: .bundled, archive: archive).allSatisfy { $0.runs.isEmpty })
    }

    @Test func liveOnlyAndMaskedBossesStaySeparateFromCatalogEntries() throws {
        let live = DeadlyAssaultCycleBrief(cycleId: "2", startsAt: now, endsAt: now, artworkURL: nil, selectableBuffs: [],
                                         stages: [stage("Clockwork Sentinel"), stage("Newborn Chain - ???"), stage("???")],
                                         savedAt: nil)
        let sentinelIntel = try intel(named: "Sentinel Prototype", wikiTitle: "Clockwork Sentinel")
        let kelimIntel = try intel(named: "Newborn Chain - Nameless Kelim", wikiTitle: "Newborn Chain - ???")
        let bosses = BossShowcase.project(catalog: .bundled, currentCycle: live, intel: [sentinelIntel, kelimIntel])

        #expect(bosses.filter(\.hasCatalogEntry).count == 25)
        #expect(bosses.count == 28)
        let sentinel = bosses.first { $0.name == "Clockwork Sentinel" }
        #expect(sentinel?.hasCatalogEntry == false)
        #expect(sentinel?.overhangScale == 1)
        #expect(sentinel?.stages.map(\.bossName) == ["Clockwork Sentinel"])
        #expect(sentinel?.intel?.name == "Sentinel Prototype")
        #expect(sentinel?.weaknesses == [.ether])
        #expect(sentinel?.resistances == [.fire])

        let butcher = bosses.first { $0.name == "Dead End Butcher" }
        #expect(butcher?.hasCatalogEntry == true)
        #expect(butcher?.overhangScale == 0.84)
        #expect(bosses.first { $0.name == "Notorious - Dead End Butcher" }?.overhangScale == 1)

        let kelim = try #require(bosses.first { $0.name == "Newborn Chain - Nameless Kelim" })
        #expect(kelim.hasCatalogEntry)
        #expect(kelim.stages.isEmpty)
        #expect(kelim.intel?.name == "Newborn Chain - Nameless Kelim")
        for name in ["Newborn Chain - ???", "???"] {
            let masked = bosses.first { $0.name == name }
            #expect(masked?.hasCatalogEntry == false)
            #expect(masked?.shortName == name)
            #expect(masked?.stages.map(\.bossName) == [name])
            #expect(masked?.intel == nil)
            #expect(masked?.portraitURL == nil)
        }
    }

    private func stage(_ name: String) -> DeadlyAssaultStageBrief {
        DeadlyAssaultStageBrief(mode: .trial, bossName: name, enemyLevel: 70, weaknesses: [.ether],
                               resistances: [], suggestedSpecialty: nil, stageMechanic: .init(paragraphs: []),
                               performanceRule: .init(paragraphs: []), targetScores: [5_000, 10_000, 20_000])
    }

    private func intel(named name: String, wikiTitle: String) throws -> BossIntel {
        try JSONDecoder().decode(BossIntel.self, from: Data("""
            {"name":"\(name)","wikiTitle":"\(wikiTitle)","weaknesses":["Ice"],
             "resistances":["Fire"],"phases":[],"overview":{"paragraphs":[]}}
            """.utf8))
    }
}
