import Foundation
import Testing
@testable import StationCore

/// Imports more than six months apart can lose the pulls in between, S-ranks included. These histories hold streaks
/// the game can't produce.
struct PullHistoryGapTests {
    static let miyabi: (Int, Rarity) = (1091, .s), yixuan: (Int, Rarity) = (1371, .s)
    static let nekomata: (Int, Rarity) = (1021, .s), koleda: (Int, Rarity) = (1101, .s)

    static func filler(_ count: Int) -> [(Int, Rarity)] { PullHistoryTests.filler(count) }

    static func history(_ items: [(Int, Rarity)], on channel: SignalChannel = .exclusive) -> PullHistory {
        PullHistory(records: PullHistoryTests.pulls(channel, from: 1, items))
    }

    static func summary(_ items: [(Int, Rarity)], on channel: SignalChannel = .exclusive)
        -> PullHistory.ChannelSummary {
        history(items, on: channel).summary(of: channel, standardPool: PullHistoryTests.standardPool)
    }

    static func luck(_ items: [(Int, Rarity)]) -> PullLuck {
        PullLuck(history: history(items), channel: .exclusive, standardPool: PullHistoryTests.standardPool)
    }

    @Test func anImportAfterHoYoPurgedPullsDoesNotScoreTheJoinedStreak() throws {
        let archive = Self.history([Self.miyabi] + Self.filler(50))
        let served = Array(PullHistoryTests.pulls(.exclusive, from: 1000, Self.filler(59) + [Self.yixuan]).reversed())
        var run = SignalImportRun(archive: archive).applying(.youPasteLink(SignalImportRunTests.link))
            .applying(.linkAccepted(nil))
        for start in stride(from: 0, through: 60, by: 20) {
            run = run.applying(.pageArrived(SignalLogPage(uid: StoreFixtures.uid,
                                                          records: Array(served.dropFirst(start).prefix(20)),
                                                          receivedAt: SignalFixtures.now)))
        }
        for channel in SignalChannel.importOrder.dropFirst() {
            run = run.applying(.pageArrived(SignalImportRunTests.page(0, startingAt: 1, on: channel)))
        }
        guard case .completed(let imported) = run.state else {
            Issue.record("Expected a completed import, got \(run.state)")
            return
        }

        #expect(imported.added[.exclusive] == 60)
        let summary = imported.history.summary(of: .exclusive, standardPool: PullHistoryTests.standardPool)
        #expect(summary.sRanks.map(\.pity) == [1, 110])
        #expect(summary.sRanks.map(\.isFullStreak) == [false, false])
        #expect(summary.sRanks.map(\.outcome) == [.noFiftyFifty, .noFiftyFifty])
        #expect(summary.averagePullsPerS == nil)
        #expect(summary.fiftyFiftyWins == 0)

        var store = PullHistoryStore()
        store.merge(imported.history.records, for: StoreFixtures.uid)
        store.recordImport(for: StoreFixtures.uid, at: imported.importedAt, pityEvidence: imported.pityEvidence)
        #expect(store.verifiedPity(on: .exclusive, for: StoreFixtures.uid,
                                   standardPool: StandardPool(agents: [AgentID(1021)], wEngines: []))
            == GachaPity(pulls: 0, guaranteed: false))
    }

    @Test(arguments: [(SignalChannel.exclusive, 90), (.stable, 90), (.wEngine, 80), (.bangboo, 80)])
    func onlyAStreakWithinHardPityIsFull(channel: SignalChannel, hardPity: Int) {
        for (length, isFull) in [(hardPity, true), (hardPity + 1, false)] {
            let items = [Self.miyabi] + Self.filler(length - 1) + [Self.yixuan]
            #expect(Self.summary(items, on: channel).sRanks.map(\.isFullStreak) == [false, isFull])
            let log = Self.history(items, on: channel).log(of: channel)
            #expect(log.map(\.pity) == [1] + Array(1...length))
            #expect(log.map(\.isPityExact) == [false] + Array(repeating: isFull, count: length))
        }
    }

    @Test func anOpenStreakAtHardPityHasNoKnownPityOrGuarantee() {
        let last = Self.summary([Self.nekomata] + Self.filler(89))
        #expect(last.isPityExact)
        #expect(last.gachaPity == GachaPity(pulls: 89, guaranteed: true))

        let items = [Self.nekomata] + Self.filler(90)
        let missing = Self.summary(items)
        #expect(!missing.isPityExact)
        #expect(!missing.isGuaranteed)
        #expect(Self.history(items).log(of: .exclusive).allSatisfy { !$0.isPityExact })
        #expect(Self.luck(items).percentile == nil)
    }

    @Test func anOffBannerSRankOnAGuaranteeIsALossWithAMissingStart() {
        let summary = Self.summary([Self.nekomata] + Self.filler(9) + [Self.koleda] + Self.filler(4) + [Self.miyabi]
            + Self.filler(3))
        #expect(summary.sRanks.map(\.outcome) == [.lost, .lost, .guaranteed])
        #expect(summary.sRanks.map(\.isFeatured) == [false, false, true])
        #expect(summary.sRanks.map(\.isFullStreak) == [false, false, true])
        let log = Self.history([Self.nekomata] + Self.filler(9) + [Self.koleda, Self.miyabi])
            .log(of: .exclusive, standardPool: PullHistoryTests.standardPool)
        #expect(log.filter(\.hasGap).count == 10)
        #expect(log.last?.isPityExact == true)
        #expect(summary.averagePullsPerS == 5)
        #expect(summary.fiftyFiftyLosses == 2)
        #expect(summary.gachaPity == GachaPity(pulls: 3, guaranteed: false))
    }

    @Test func luckIsCountedFromTheSRankThatEndsTheGap() throws {
        let after = [Self.yixuan] + Self.filler(19) + [Self.miyabi] + Self.filler(5)
        let gapped = try #require(Self.luck([Self.nekomata] + Self.filler(109) + after).percentileInput)
        #expect(gapped.observed == 1)
        #expect(gapped.pulls == 25)
        #expect(gapped == Self.luck(after).percentileInput)
    }
}
