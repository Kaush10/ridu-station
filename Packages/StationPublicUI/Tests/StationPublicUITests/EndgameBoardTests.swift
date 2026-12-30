import Foundation
import StationCore
import SwiftUI
import Testing
@testable import StationPublicUI

struct EndgameBoardTests {
    #if os(macOS)
    @Observable fileprivate final class Motion {
        var drag: CGFloat = 0
    }

    @Test func draggingTheScanMovesBothLayersWithoutRebuildingItsContents() throws {
        @Bindable var motion = Motion()
        var scans: [Int] = []
        var fractions: [CGFloat] = []
        func layers(roster: Int) -> some View {
            EndgameScanLayers(width: 240, reduceMotion: false, progress: 1, drag: $motion.drag) { fraction in
                let _ = fractions.append(fraction)
                Color.black
            } scan: {
                let _ = scans.append(roster)
                Color.white
            }
        }
        _ = NSApplication.shared
        let host = NSHostingView(rootView: layers(roster: 1))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 240, height: 400),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        let initial = scans.count
        try #require(initial > 0)
        for step in 1...120 {
            motion.drag = CGFloat(step)
            host.layoutSubtreeIfNeeded()
        }
        #expect(fractions.last == 0.5)
        #expect(scans.count == initial)
        host.rootView = layers(roster: 2)
        host.layoutSubtreeIfNeeded()
        #expect(scans.last == 2)
    }
    #endif

    @Test func bossArtKeepsTopCenterAlignmentWhenCropped() {
        let frame = CGSize(width: 252, height: 212)
        let place = EndgameBossStage.topCenteredFill
        #expect(place(CGSize(width: 252, height: 504), frame) == CGRect(x: 0, y: 0, width: 252, height: 504))
        #expect(place(CGSize(width: 424, height: 212), frame) == CGRect(x: -86, y: 0, width: 424, height: 212))
    }

    @Test func guestMemoTracksExplicitWindowsAndTheLastSecondOfTheScheduledCycle() throws {
        let opens = america(12, 4, 4, 0)
        let closes = america(12, 6, 4, 0)
        let endgame = CatalogEndgame(bosses: [], assaultLineups: [], shiyuWindows: [.init(opens: opens, closes: closes)])
        let catalog = try PublicCatalog(generatedAt: opens, agents: [], wEngines: [], bangboos: [], discSets: [],
                                        coming: [], codes: [], endgame: endgame)
        var inputs = PublicInputs(now: opens.addingTimeInterval(-1), catalog: catalog)
        let reset = america(12, 11, 4, 0)
        for jump in [[inputs.now, opens], [closes, closes.addingTimeInterval(-1)], [reset.addingTimeInterval(-1), reset]] {
            let memo = EndgameBoard.CoreMemo()
            for time in jump {
                inputs.now = time
                let board = EndgameBoard(inputs, coreMemo: memo)
                #expect(board.shiyu == EndgameBoard(inputs).shiyu)
            }
        }
    }

    @Test func thePageUnderAScanStaysEqualUntilSomethingItShowsChanges() async throws {
        let inputs = try await openScene(.endgame).inputs
        let board = EndgameBoard(inputs)
        let newReset = EndgameBoard(try await openScene(.endgameNewReset).inputs)
        let scan = await EndgameSquadScanPlanner.solve(
            bosses: EndgameSquadScanPlanner.defaultBosses(inputs: inputs, board: board), pinsByEncounter: [:],
            mode: .ranked, context: .init(inputs: inputs, board: board))
        let saved = EndgameSquadScanSavedGroups(thisCycle: [try #require(scan.record)], earlierCycles: [])

        func page(_ board: EndgameBoard = board, in region: ServerRegion = .america, of shown: ServerRegion = .america,
                  buffs: Bool = true, reading: Bool = false,
                  saved: EndgameSquadScanSavedGroups = .init(thisCycle: [], earlierCycles: []),
                  reduceMotion: Bool = false, scale: CGFloat = 2) -> EndgameBody {
            EndgameBody(board: board, format: EndgameFormat(region: region), region: shown, hasSelectableBuffs: buffs,
                        read: EndgameReadState(reading: reading), savedScans: saved, reduceMotion: reduceMotion,
                        displayScale: scale) { _ in }
        }
        #expect(page() == page())
        for changed in [page(newReset), page(in: .europe), page(of: .europe), page(buffs: false), page(reading: true),
                        page(saved: saved), page(reduceMotion: true), page(scale: 3)] {
            #expect(page() != changed)
        }

        func instrument(_ board: EndgameBoard = board, in region: ServerRegion = .america,
                        of shown: ServerRegion = .america, expanded: Bool = false) -> EndgameInstrument {
            EndgameInstrument(board: board, format: EndgameFormat(region: region), region: shown,
                              expanded: expanded) { _ in }
        }
        #expect(instrument() == instrument())
        for changed in [instrument(newReset), instrument(in: .europe), instrument(of: .europe),
                        instrument(expanded: true)] {
            #expect(instrument() != changed)
        }
    }

    @Test func rootMatchesPaper() async throws {
        let board = EndgameBoard(try await openScene(.endgame).inputs)

        #expect(board.readout == "SHIYU S · ASSAULT 6/9 · 19H")
        #expect(board.lip == .amber)
        #expect(board.shareable == EndgameCycleRef(.assault, 1023))

        guard case .live(let shiyu) = board.shiyu else { throw Unexpected.panel }
        #expect(shiyu.cycle.opens == america(11, 27, 4, 0))
        #expect(shiyu.frontier == 7)
        #expect(shiyu.score == 38_640)
        #expect(shiyu.best?.score == 41_020)
        #expect(shiyu.best?.opens == america(10, 30, 4, 0))
        #expect(shiyu.toBeat == nil)
        #expect(shiyu.sides.map(\.score) == [20_110, 18_530])
        #expect(shiyu.sides.map(\.clearSeconds) == [98, 124])
        #expect(shiyu.sides.map(\.lineup.names) == ["Miyabi · Yanagi · Astra Yao", "Yixuan · Ju Fufu · Yuzuha"])
        #expect(shiyu.sides.map(\.lineup.bangboo?.name) == ["Penguinboo", "Paperboo"])

        guard case .live(let assault) = board.assault else { throw Unexpected.panel }
        #expect(assault.cycle.stars == 6)
        #expect(assault.cycle.score == 14_920)
        #expect(assault.change == 1_370)
        #expect(assault.cycle.topRankBasisPoints == 1_840)
        #expect(assault.best?.score == 16_380)
        #expect(assault.best?.mark == .stars(8))
        #expect(assault.bosses.map(\.name) == ["Corrupted Overlord Pompey", "Dead End Butcher", "Typhon Destroyer"])
        #expect(assault.bosses.map(\.weaknesses) == [[.fire], [.ice], [.electric]])
        #expect(assault.bosses.map { $0.buffs.map(\.name) } == [["Stun"], ["Anomaly"], ["Assist"]])
        #expect(assault.bosses.map(\.run?.stars) == [3, 2, 1])
        #expect(assault.bosses.map(\.run?.score) == [7_240, 4_860, 2_820])
        #expect(assault.bosses.map(\.run?.delta) == [
            EndgameDelta(amount: 2_140, since: america(9, 26, 4, 0)),
            EndgameDelta(amount: 610, since: america(10, 24, 4, 0)),
            EndgameDelta(amount: -1_380, since: america(11, 7, 4, 0)),
        ])
        #expect(assault.bosses.map(\.run?.lineup?.names) == [
            "Yixuan · Ju Fufu · Yuzuha", "Miyabi · Yanagi · Astra Yao", "\u{4a}ane · Vivian · Trigger",
        ])
        #expect(assault.bosses.map(\.run?.lineup?.bangboo?.name) == ["Paperboo", "Penguinboo", "Luckyboo"])
    }

    @Test func theHeadTrackAndSeasonComeFromTheArchive() async throws {
        let board = EndgameBoard(try await openScene(.endgame).inputs)

        #expect(board.track.days.first == america(12, 4, 0, 0))
        #expect(board.track.days.last == america(12, 11, 0, 0))
        #expect(board.track.pins.map(\.kind) == [.assaultCloses, .assaultOpens, .shiyuResets])
        #expect(board.track.pins.map(\.day) == [1, 3, 7])

        let season = board.season
        #expect(season.rows.count == 28)
        #expect(season.since == america(6, 1, 8, 0))
        #expect(season.showsChart)
        #expect(season.hoyolabFrom == america(11, 7, 4, 0))
        #expect(season.shiyuBars.map(\.mark) == [.rating(.s), .rating(.s), .rating(.sPlus), .rating(.sPlus), .rating(.s)])
        #expect(season.shiyuBars.last?.isOpen == true)
        #expect(season.assaultBars.map(\.mark) == [.stars(7), .stars(8), .stars(6), .stars(6)])
        #expect(season.shiyuPoints.first?.opens == america(5, 29, 4, 0))
        #expect(season.shiyuPoints.last?.score == 38_640)
        #expect(season.assaultPoints.last?.score == 14_920)
    }

    @Test func aNewResetComparesWithTheLastCycle() async throws {
        let board = EndgameBoard(try await openScene(.endgameNewReset).inputs)

        #expect(board.readout == "SHIYU 0/7 · ASSAULT 0/9 · 7D")
        #expect(board.lip == .unlit)
        guard case .live(let shiyu) = board.shiyu, case .live(let assault) = board.assault else { throw Unexpected.panel }
        #expect(shiyu.cycle.outcome == .notAttempted)
        #expect(shiyu.toBeat?.score == 38_640)
        #expect(shiyu.toBeat?.mark == .rating(.s))
        #expect(shiyu.best?.score == 41_020)
        #expect(assault.cycle.opens == america(12, 7, 4, 0))
        #expect(assault.last?.score == 14_920)
        #expect(assault.best?.score == 16_380)
        #expect(assault.bossesTried == 0)
        #expect(assault.change == nil)
        #expect(assault.bosses.map(\.name) == ["Miasmic Fiend - Unfathomable", "Notorious - Marionette", "Sacrifice - Bringer"])
        #expect(assault.bosses.map(\.shortName) == ["Unfathomable", "Marionette", "Bringer"])
        #expect(assault.bosses.map(\.fits) == [4, 7, 2])
    }

    @Test func theTallyWindowKeepsTheFinalScoreAndNamesTheNextBosses() async throws {
        let board = EndgameBoard(try await openScene(.endgameTallying).inputs)

        #expect(board.readout == "SHIYU S · ASSAULT FINAL 6/9 · 5D")
        #expect(board.lip == .unlit)
        guard case .tallying(let tally) = board.assault else { throw Unexpected.panel }
        #expect(tally.cycle.score == 14_920)
        #expect(tally.change == 1_370)
        #expect(tally.cycle.topRankBasisPoints == 1_840)
        #expect(tally.next?.opens == america(12, 7, 4, 0))
        #expect(tally.next?.bosses.map(\.shortName) == ["Unfathomable", "Marionette", "Bringer"])
    }

    @Test func aPartialClearCountsTheBossesTried() async throws {
        let inputs = try await openScene(.endgamePartial).inputs
        let board = EndgameBoard(inputs)

        #expect(board.readout == "SHIYU 5/7 · ASSAULT 0/9 · 19H")
        #expect(board.lip == .amber)
        guard case .live(let shiyu) = board.shiyu, case .live(let assault) = board.assault else { throw Unexpected.panel }
        #expect(shiyu.cycle.outcome == .reached(frontier: 5))
        #expect(shiyu.sides.isEmpty)
        #expect(assault.bossesTried == 1)
        #expect(assault.change == nil)
        let ref = EndgameCycleRef(.assault, assault.cycle.id)
        guard case .assault(let detail) = try #require(EndgameCycleDetail(inputs, ref: ref)) else { throw Unexpected.panel }
        #expect(detail.scoreChange == nil)
        #expect(detail.starsChange == nil)
        let card = try #require(EndgameShareCard(inputs, ref: ref))
        #expect(card.primaryScore == 1_840)
        #expect(card.cycleChange == nil)
        let shiyuCard = try #require(EndgameShareCard(inputs, ref: EndgameCycleRef(.shiyu, shiyu.cycle.id)))
        #expect(shiyuCard.primaryScore == nil)
        #expect(shiyuCard.bosses.isEmpty)
        #expect(assault.bosses.map(\.run?.score) == [1_840, nil, nil])
        #expect(assault.bosses.first?.run?.delta == EndgameDelta(amount: -3_260, since: america(9, 26, 4, 0)))
    }

    @Test func theFirstCycleListsInsteadOfCharting() async throws {
        let station = try await openScene(.endgameFirstCycle)
        let sealed = EndgameBoard(station.inputs)
        guard case .live(let live) = sealed.assault else { throw Unexpected.panel }
        // This fixture first read an empty cycle. The next read brought back three new results.
        #expect(live.afterglow.beats.count == 3)
        #expect(live.cycle.score == 14_920)
        #expect(sealed.season.assaultBars.last?.mark == .stars(0))
        #expect(sealed.season.assaultBars.last?.score == 0)
        #expect(sealed.season.assaultBars.first { $0.isBest }?.score == 13_550)
        for beat in live.afterglow.beats {
            await station.acknowledgeAssaultBeat(boss: beat.boss.name, stars: beat.newStars, score: beat.newScore,
                                                isNewBest: beat.isNewBest, deltaScore: beat.deltaScore, cycleID: live.cycle.id)
        }
        let season = EndgameBoard(station.inputs).season

        #expect(!season.showsChart)
        #expect(season.isAllFromHoYoLAB)
        #expect(season.since == america(11, 30, 10, 0))
        #expect(season.rows.map(\.ref) == [
            EndgameCycleRef(.shiyu, 62031), EndgameCycleRef(.assault, 1023),
            EndgameCycleRef(.shiyu, 62030), EndgameCycleRef(.assault, 1022),
        ])
        #expect(season.rows.map(\.mark) == [.rating(.s), .stars(6), .rating(.sPlus), .stars(6)])
        #expect(season.rows.map(\.score) == [38_640, 14_920, 40_300, 13_550])
        #expect(season.rows.map(\.isBest) == [false, true, true, false])
    }

    @Test func unlinkedReadsTheCatalogsWindowsOnly() async throws {
        var inputs = try await openScene(.endgameUnlinked).inputs
        inputs.companion = PublicCompanionState()
        let board = EndgameBoard(inputs)

        #expect(board.readout == "SHIYU 6D 18H · ASSAULT 19H")
        #expect(board.lip == .amber)
        #expect(board.shareable == nil)
        #expect(board.shiyu == .resets(opens: america(11, 27, 4, 0), closes: america(12, 11, 3, 59, 59)))
        guard case .unlinked(let opens, let closes, let bosses) = board.assault else { throw Unexpected.panel }
        #expect(opens == america(11, 21, 4, 0))
        #expect(closes == america(12, 5, 4, 0))
        #expect(bosses.map(\.name) == ["Corrupted Overlord Pompey", "Dead End Butcher", "Typhon Destroyer"])
        #expect(bosses.allSatisfy { $0.run == nil && $0.fits == nil && $0.art == nil })
    }

    @Test func teamUsageCountsTheLastEightCyclesAndFindsRematches() async throws {
        let usage = EndgameTeamUsage(try await openScene(.endgame).inputs, mode: .assault)

        #expect(usage.columns.map(\.opens) == [
            america(8, 15, 4, 0), america(8, 29, 4, 0), america(9, 12, 4, 0), america(9, 26, 4, 0),
            america(10, 10, 4, 0), america(10, 24, 4, 0), america(11, 7, 4, 0), america(11, 21, 4, 0),
        ])
        #expect(usage.rows.map(\.face.name) == [
            "Yixuan", "Ju Fufu", "Yuzuha", "Miyabi", "Yanagi", "Astra Yao", "\u{4a}ane", "Vivian", "Trigger",
        ])
        #expect(usage.rows.map(\.count) == [8, 6, 6, 8, 7, 8, 4, 4, 2])
        #expect(usage.rematches.map(\.shortName) == ["Pompey", "Butcher", "Typhon"])
        #expect(usage.rematches.map(\.fights.count) == [3, 4, 2])
        #expect(usage.rematches.map(\.fights.first?.opens) == [america(8, 29, 4, 0), america(8, 15, 4, 0), america(11, 7, 4, 0)])
        #expect(usage.rematches.map(\.previous?.opens) == [america(9, 26, 4, 0), america(10, 24, 4, 0), america(11, 7, 4, 0)])
        #expect(usage.rematches.map(\.change) == [2_140, 610, -1_380])
    }

    @Test func theCycleDetailSuggestsOwnedAgentsForTheWeakestBoss() async throws {
        let inputs = try await openScene(.endgame).inputs
        guard case .assault(let detail) = try #require(EndgameCycleDetail(inputs, ref: EndgameCycleRef(.assault, 1023)))
        else { throw Unexpected.panel }

        #expect(detail.scoreChange == 1_370)
        #expect(detail.starsChange == 0)
        #expect(detail.last?.opens == america(11, 7, 4, 0))
        #expect(detail.suggestion?.boss.name == "Typhon Destroyer")
        #expect(detail.suggestion?.weakness == .electric)
        #expect(detail.suggestion?.agents.map(\.name) == ["Rina", "Grace", "Anby"])
        #expect(detail.cover.map(\.boss.shortName) == ["Pompey", "Butcher"])
        #expect(detail.cover.map(\.agent) == ["Ju Fufu", "Miyabi"])
    }

    @Test func theShareCardPairsTheCycleWithTheOtherModeBesideIt() async throws {
        let inputs = try await openScene(.endgame).inputs
        let card = try #require(EndgameShareCard(inputs, ref: EndgameCycleRef(.assault, 1023)))

        #expect(card.nickname == "Proxy")
        #expect(card.isOpen)
        #expect(card.assault?.score == 14_920)
        #expect(card.shiyu?.id == 62031)
        #expect(card.bosses.map(\.stars) == [3, 2, 1])
        #expect(card.heroName == "Yixuan")

        let older = try #require(EndgameShareCard(inputs, ref: EndgameCycleRef(.assault, 1021)))
        #expect(older.shiyu?.opens == america(10, 30, 4, 0))
        #expect(older.heroName == "Yixuan")
    }

    @Test func theShareCardHeroReadsRemoteArtOnlyWhenTheServicesAllowIt() async throws {
        var inputs = try await openScene(.endgame).inputs
        #expect(EndgameShareCard(inputs, ref: EndgameCycleRef(.assault, 1023))?.hero == nil)

        inputs.remoteArt = true
        let card = try #require(EndgameShareCard(inputs, ref: EndgameCycleRef(.assault, 1023)))
        #expect(card.hero == URL(string: "https://enka.network/ui/zzz/IconRole44.png"))
    }

    @Test func formatsReadOnTheServerClock() {
        let format = EndgameFormat(region: .america)

        #expect(EndgameFormat.spanText(6 * 86_400 + 18 * 3600 + 19 * 60) == "6d 18h")
        #expect(EndgameFormat.spanText(18 * 3600 + 19 * 60) == "19h")
        #expect(EndgameFormat.spanText(25 * 60) == "25m")
        #expect(EndgameFormat.signed(-1_380) == "\u{2212}1,380")
        #expect(EndgameFormat.topPercent(1_840) == "18.4%")
        #expect(EndgameFormat.clear(98) == "1:38")
        #expect(format.range(america(11, 21, 4, 0), america(12, 5, 4, 0)) == "Nov 21 – Dec 5")
        #expect(format.compactRange(america(11, 13, 4, 0), america(11, 27, 3, 59, 59)) == "Nov 13 – 27")
        #expect(format.reset(america(12, 11, 3, 59, 59)) == "4:00 AM")
        #expect(format.serverLine(.america, resetsAt: america(12, 5, 4, 0)) == "America server · resets 4:00 AM (UTC\u{2212}5)")
        #expect(format.serverLine(.america, resetsAt: nil) == "America server")
    }

    @Test func adversityChallengesCarryAdversityBadgeAndCompanionIntel() async throws {
        let board = EndgameBoard(try await openScene(.endgameAdversity).inputs)
        guard case .live(let assault) = board.assault else { throw Unexpected.panel }

        let adversity = try #require(assault.bosses.first { $0.isAdversity })
        #expect(adversity.name == "Clockwork Sentinel")
        #expect(adversity.weaknesses == [.wind, .ice])
        #expect(adversity.resistances == [.physical])
        #expect(adversity.stunDuration == 15)
        #expect(adversity.stunMultiplier == 175)
        #expect(adversity.run?.score == 24_800)
        #expect(adversity.run?.stars == 3)
        #expect(adversity.buffs.map(\.name) == ["Heartcrusher"])

        let trial = try #require(assault.bosses.first { $0.name == "Corrupted Overlord Pompey" })
        #expect(!trial.isAdversity)
        #expect(trial.resistances == [.electric])
        #expect(trial.stunDuration == 12)
    }

    @Test func guestEndgameSurfacesLiveWikiBossesAndDeterministicShiyuWithoutCatalogEndgame() async throws {
        var inputs = try await openScene(.endgameColdStart).inputs
        inputs.catalog = try PublicCatalog(generatedAt: inputs.catalog.generatedAt, agents: inputs.catalog.agents,
                                           wEngines: inputs.catalog.wEngines, bangboos: inputs.catalog.bangboos,
                                           discSets: inputs.catalog.discSets, coming: inputs.catalog.coming,
                                           codes: inputs.catalog.codes, endgame: .none)

        let board = EndgameBoard(inputs)
        #expect(!board.isLinked)
        #expect(board.shiyu == .resets(opens: america(11, 27, 4, 0), closes: america(12, 11, 3, 59, 59)))
        #expect(board.readout == "SHIYU 6D 18H · ASSAULT 19H")
        #expect(board.lip == .amber)

        guard case .unlinked(let opens, let closes, let bosses) = board.assault else { throw Unexpected.panel }
        #expect(opens == america(11, 21, 4, 0))
        #expect(closes == america(12, 5, 4, 0))
        #expect(bosses.map(\.name) == [
            "Corrupted Overlord Pompey", "Dead End Butcher", "Typhon Destroyer", "Clockwork Sentinel",
            "Unknown Corruption Complex",
        ])
        let pompey = try #require(bosses.first { $0.name == "Corrupted Overlord Pompey" })
        #expect(pompey.weaknesses == [.fire])
        #expect(pompey.resistances == [.electric])
        #expect(pompey.stunDuration == 12)
        #expect(pompey.stunMultiplier == 150)
        #expect(pompey.suggestedSpecialty == .stun)
        #expect(bosses.first { $0.name == "Clockwork Sentinel" }?.isAdversity == true)
        #expect(bosses.first { $0.name == "Unknown Corruption Complex" }?.showsAllResZero == true)
    }

    @Test func assaultLeadsWhenItClosesFirstAndHeadStatusMatchesMode() async throws {
        let root = EndgameBoard(try await openScene(.endgame).inputs)
        #expect(root.assaultLeads)
        #expect(root.headStatus == .init(mode: .assault(bossStars: [3, 2, 1]), timer: "19H", isUrgent: true,
                                         accessibilitySummary: root.readout.lowercased()))

        let tallying = EndgameBoard(try await openScene(.endgameTallying).inputs)
        #expect(!tallying.assaultLeads)
        #expect(tallying.headStatus?.mode == .shiyu(cleared: 7, total: 7, rating: "S"))
        #expect(tallying.headStatus?.isUrgent == false)

        let unlinked = EndgameBoard(try await openScene(.endgameColdStart).inputs)
        #expect(unlinked.assaultLeads)
        #expect(unlinked.headStatus == .init(mode: .assault(bossStars: [0, 0, 0]), timer: "19H", isUrgent: true,
                                             accessibilitySummary: unlinked.readout.lowercased()))
    }

    enum Unexpected: Error {
        case panel
    }
}
