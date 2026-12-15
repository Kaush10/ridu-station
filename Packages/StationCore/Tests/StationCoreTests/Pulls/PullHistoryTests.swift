import Foundation
import Testing
@testable import StationCore

struct PullHistoryTests {
    static let standardPool: Set<Int> = [1021, 1101, 14102]
    static let start = Date(timeIntervalSince1970: 1_780_000_000)

    static func pulls(_ channel: SignalChannel, from firstID: UInt64, _ items: [(Int, Rarity)]) -> [PullRecord] {
        items.enumerated().map { offset, item in
            let id = firstID + UInt64(offset)
            return PullRecord(id: PullID(rawValue: id), channel: channel, itemID: item.0, name: "Item \(item.0)",
                              kind: PullItemKind(itemID: item.0)!, rarity: item.1,
                              time: start.addingTimeInterval(Double(offset) * 60))
        }
    }

    static func filler(_ count: Int) -> [(Int, Rarity)] { Array(repeating: (12001, .b), count: count) }

    @Test func reimportingOverlappingPagesAddsNothing() {
        let first = Self.pulls(.exclusive, from: 100, Self.filler(30))
        let history = PullHistory().merging(first)
        let overlap = Self.pulls(.exclusive, from: 120, Self.filler(15))
        let merged = history.merging(overlap)
        #expect(merged.records.count == 35)
        #expect(merged.merging(overlap) == merged)
        #expect(merged.records.map(\.id.rawValue) == Array(100...134))
    }

    @Test func keepsArchivedRecordsTheServerNoLongerReturns() {
        let purged = Self.pulls(.stable, from: 1, Self.filler(5))
        let recent = Self.pulls(.stable, from: 500, Self.filler(3))
        let history = PullHistory(records: purged).merging(recent)
        #expect(history.records.map(\.id.rawValue) == [1, 2, 3, 4, 5, 500, 501, 502])
        #expect(history.contains(PullID(rawValue: 3)))
        #expect(!history.contains(PullID(rawValue: 6)))
    }

    @Test func pityCountsPullsSinceTheLastSAndA() {
        let items = Self.filler(70) + [(1091, .s)] + Self.filler(4) + [(13001, .a)] + Self.filler(7)
        let summary = PullHistory(records: Self.pulls(.exclusive, from: 1, items))
            .summary(of: .exclusive, standardPool: Self.standardPool)
        #expect(summary.totalPulls == 83)
        #expect(summary.pity == 12)
        #expect(summary.aRankPity == 7)
        #expect(summary.pullsPerS == [71])
        #expect(summary.isGuaranteed == false)
        #expect(summary.gachaPity == GachaPity(pulls: 12, guaranteed: false))
    }

    @Test func offBannerSMakesTheNextOneGuaranteedAndCountsLuck() {
        let items = Self.filler(79) + [(1021, .s)]
            + Self.filler(9) + [(1091, .s)]
            + Self.filler(59) + [(1261, .s)]
            + Self.filler(74) + [(1101, .s)]
            + Self.filler(3)
        let summary = PullHistory(records: Self.pulls(.exclusive, from: 1, items))
            .summary(of: .exclusive, standardPool: Self.standardPool)
        #expect(summary.pullsPerS == [80, 10, 60, 75])
        #expect(summary.averagePullsPerS == 145.0 / 3)
        #expect(summary.fiftyFiftyWins == 1)
        #expect(summary.fiftyFiftyLosses == 2)
        #expect(summary.isGuaranteed == true)
        #expect(summary.pity == 3)
    }

    @Test func channelsKeepSeparatePity() {
        let history = PullHistory(records: Self.pulls(.exclusive, from: 1, Self.filler(5) + [(1091, .s)])
            + Self.pulls(.wEngine, from: 100, Self.filler(20) + [(14102, .s)] + Self.filler(2))
            + Self.pulls(.bangboo, from: 200, Self.filler(9)))
        let wEngine = history.summary(of: .wEngine, standardPool: Self.standardPool)
        #expect(history.summary(of: .exclusive, standardPool: Self.standardPool).pity == 0)
        #expect(wEngine.pity == 2)
        #expect(wEngine.isGuaranteed)
        #expect(wEngine.fiftyFiftyLosses == 1)
        let bangboo = history.summary(of: .bangboo, standardPool: Self.standardPool)
        #expect(bangboo.pity == 9)
        #expect(bangboo.averagePullsPerS == nil)
    }

    @Test func stableChannelNeverTracksAGuarantee() {
        let summary = PullHistory(records: Self.pulls(.stable, from: 1, Self.filler(50) + [(1021, .s)]))
            .summary(of: .stable, standardPool: Self.standardPool)
        #expect(summary.isGuaranteed == false)
        #expect(summary.fiftyFiftyLosses == 0)
        #expect(summary.pullsPerS == [51])
    }

    @Test func aStreakWithAnUnknownStartIsNeverScored() {
        func summary(_ items: [(Int, Rarity)]) -> PullHistory.ChannelSummary {
            PullHistory(records: Self.pulls(.exclusive, from: 1, items))
                .summary(of: .exclusive, standardPool: Self.standardPool)
        }

        let open = summary(Self.filler(68))
        #expect(open.pity == 68)
        #expect(!open.isPityExact)
        #expect(open.averagePullsPerS == nil)

        let featuredFirst = summary(Self.filler(51) + [(1091, .s)] + Self.filler(12))
        #expect(featuredFirst.sRanks.map(\.outcome) == [.noFiftyFifty])
        #expect(featuredFirst.sRanks.map(\.isFeatured) == [true])
        #expect(featuredFirst.sRanks.map(\.isFullStreak) == [false])
        #expect(featuredFirst.fiftyFiftyWins == 0)
        #expect(featuredFirst.averagePullsPerS == nil)
        #expect(featuredFirst.pity == 12)
        #expect(featuredFirst.isPityExact)
    }

    @Test func guaranteedAndPartialStreaksStayOutOfTheWinRate() {
        let items = Self.filler(2) + [(1101, .s)] + Self.filler(67) + [(1091, .s)] + Self.filler(6) + [(1021, .s)]
        let summary = PullHistory(records: Self.pulls(.exclusive, from: 1, items))
            .summary(of: .exclusive, standardPool: Self.standardPool)
        #expect(summary.sRanks.map(\.outcome) == [.lost, .guaranteed, .lost])
        #expect(summary.fullStreaks.map(\.pity) == [68, 7])
        #expect(summary.averagePullsPerS == 37.5)
        #expect(summary.fiftyFiftyWins == 0)
        #expect(summary.fiftyFiftyLosses == 2)
        #expect(summary.isGuaranteed)
    }

    @Test func theLogCountsPityAndRestartsAfterAnSRank() {
        let history = PullHistory(records: Self.pulls(.wEngine, from: 1, [
            (12001, .b), (13001, .a), (14102, .s), (12001, .b), (14109, .s), (13001, .a),
        ]) + Self.pulls(.stable, from: 50, Self.filler(3)))
        let log = history.log(of: .wEngine)
        #expect(log.map(\.id.rawValue) == [1, 2, 3, 4, 5, 6])
        #expect(log.map(\.pity) == [1, 2, 3, 1, 2, 1])
        #expect(log.map(\.isPityExact) == [false, false, false, true, true, true])
        #expect(history.log(of: .bangboo).isEmpty)
    }

    @Test func roundTripsAsAPlainRecordArray() throws {
        let history = PullHistory(records: Self.pulls(.exclusive, from: 1_732_150_931_000_108_742, [(1091, .s)]))
        let json = try JSONEncoder().encode(history)
        #expect(String(decoding: json, as: UTF8.self).contains(#""id":"1732150931000108742""#))
        #expect(try JSONDecoder().decode(PullHistory.self, from: json) == history)
    }

    @Test(arguments: [(1091, PullItemKind.agent), (14102, .wEngine), (12001, .wEngine), (53001, .bangboo)])
    func itemIDsTellTheKind(itemID: Int, kind: PullItemKind) {
        #expect(PullItemKind(itemID: itemID) == kind)
    }

    @Test func unknownItemIDsHaveNoKind() {
        #expect(PullItemKind(itemID: 999) == nil)
        #expect(PullItemKind(itemID: 70_000) == nil)
    }
}
