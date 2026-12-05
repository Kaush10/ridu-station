import Foundation
import Testing
@testable import StationCore

struct PullLuckTests {
    static let standard: Set<Int> = [1141, 1211]
    static let paperSRanks: [(Int, String, Int)] = [
        (1431, "Ye Shunguang", 72), (1261, "\u{4a}ane", 45), (1091, "Miyabi", 71), (1211, "Rina", 74),
        (1371, "Yixuan", 76), (1201, "Harumasa", 67), (1141, "Lycaon", 81),
    ]

    static var paperExclusive: PullHistory {
        var records: [PullRecord] = []
        func pull(_ item: Int, _ name: String, _ rarity: Rarity) {
            records.append(PullRecord(id: PullID(rawValue: 1_000 + UInt64(records.count)), channel: .exclusive,
                                      itemID: item, name: name, kind: rarity == .s ? .agent : .wEngine, rarity: rarity,
                                      time: Date(timeIntervalSince1970: 1_760_000_000 + Double(records.count) * 600)))
        }
        for (item, name, pity) in paperSRanks {
            for _ in 1..<pity { pull(12_001, "[Lunar] Pleniluna", .b) }
            pull(item, name, .s)
        }
        for _ in 0..<62 { pull(12_001, "[Lunar] Pleniluna", .b) }
        return PullHistory(records: records)
    }

    @Test func paperExclusiveLuck() throws {
        let luck = PullLuck(history: Self.paperExclusive, channel: .exclusive, standardPool: Self.standard)

        #expect(luck.summary.totalPulls == 548)
        #expect(luck.summary.gachaPity == GachaPity(pulls: 62, guaranteed: true))
        #expect(luck.summary.sRanks.map(\.pity) == [72, 45, 71, 74, 76, 67, 81])
        #expect(luck.summary.sRanks.map(\.outcome) == [.won, .won, .won, .lost, .guaranteed, .won, .lost])
        #expect(luck.summary.fiftyFiftyWins == 4)
        #expect(luck.summary.fiftyFiftyLosses == 2)
        #expect(luck.fiftyFiftyRate == 4.0 / 6)
        #expect(luck.featuredRate == 0.5)
        #expect(try #require(luck.summary.averagePullsPerS) == 486.0 / 7)
        #expect(abs(luck.expectedPity - 62.29733203963095) < 1e-9)
        #expect(abs(try #require(luck.percentile) - 37.28220863716518) < 1e-9)
    }

    @Test func aChannelWithoutAFiftyFiftyCountsEverySRank() throws {
        let records = (1...80).map { (index: Int) -> PullRecord in
            let isSRank = index == 60
            let itemID = isSRank ? 54_001 : 53_001
            let rarity: Rarity = isSRank ? .s : .a
            return PullRecord(id: PullID(rawValue: UInt64(index)), channel: .bangboo, itemID: itemID,
                              name: "Bangboo", kind: .bangboo, rarity: rarity, time: Date(timeIntervalSince1970: 0))
        }
        let luck = PullLuck(history: PullHistory(records: records), channel: .bangboo, standardPool: [54_001])

        #expect(!luck.hasFiftyFifty)
        #expect(luck.fiftyFiftyRate == nil)
        #expect(luck.summary.sRanks.map(\.outcome) == [.noFiftyFifty])
        #expect(luck.summary.pity == 20)
        #expect(abs(luck.expectedPity - 49.85447515946428) < 1e-9)
        #expect(abs(try #require(luck.percentile) - 35.351738364388844) < 1e-9)
        #expect(PullLuck(history: PullHistory(), channel: .exclusive, standardPool: []).percentile == nil)
    }

    @Test func percentileIsExactOnModelsSmallEnoughToCountByHand() throws {
        let everyPull = try #require(PityModel(baseRate: 1, softPityStart: 1, softPityStep: 0, hardPity: 1, featuredRate: 1))
        #expect(PullLuck.percentile(of: 3, in: 3, model: everyPull) == 50)
        #expect(PullLuck.percentile(of: 2, in: 3, model: everyPull) == 0)
        #expect(PullLuck.percentile(of: 4, in: 3, model: everyPull) == 100)

        let coin = try #require(PityModel(baseRate: 1, softPityStart: 1, softPityStep: 0, hardPity: 1, featuredRate: 0.5))
        #expect(PullLuck.percentile(of: 1, in: 2, model: coin) == 37.5)
        #expect(PullLuck.percentile(of: 2, in: 2, model: coin) == 87.5)
    }
}
