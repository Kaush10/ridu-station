import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct PullImportFlowTests {
    private let pasted = PullImportFlow.Pasted("https://public-operation-nap-sg.hoyoverse.com/common/gacha_record/api/"
        + "getGachaLog?authkey_ver=1&authkey=c2VjcmV0LWtleQ%3D%3D&game_biz=nap_global&region=prod_gf_us")

    @Test func aPasteShowsTheHostAndNeverTheAuthkey() {
        #expect(pasted.shown == "public-operation-nap-sg.hoyoverse.com/…/getGachaLog?authkey=••••••••")
        #expect(!pasted.shown.contains("c2VjcmV0"))
        #expect(pasted.checks.map(\.found) == [true, true, true])
        let article = PullImportFlow.Pasted("https://www.hoyolab.com/article/31884207")
        #expect(article.shown == "hoyolab.com/article/31884207")
        #expect(article.checks.map(\.found) == [false, false, false])
        #expect(PullImportFlow.Pasted("not a link").isLink == false)
    }

    @Test func aReadEndsInOneOutcome() {
        let reading = PullImportFlow.idle.on(.youPaste(pasted))
        #expect(reading.isReading)
        #expect(reading.on(.youPaste(pasted)) == reading)
        #expect(reading.on(.youAdd) == reading)
        #expect(reading.on(.importer(.failed(.emptyHistory), selected: nil)) == .nothingNew(link: pasted, summary: nil))
        #expect(reading.on(.importer(.failed(.expiredAuthkey), selected: nil))
            == .failed(link: pasted, error: .expiredAuthkey))
        #expect(reading.on(.importer(.failed(.expiredAuthkey), selected: nil)).on(.youAdd)
            == .failed(link: pasted, error: .expiredAuthkey))
    }

    @Test func stoppingOrClosingForgetsTheRead() {
        let reading = PullImportFlow.idle.on(.youPaste(pasted))
        #expect(reading.on(.youStop) == .idle)
        #expect(reading.on(.youClose) == .idle)
        let failed = reading.on(.importer(.failed(.network), selected: nil))
        #expect(failed.on(.youPaste(pasted)).isReading)
    }
}

@MainActor
struct PullsImportSheetTests {
    private func read(_ scene: PublicFixtureScene, until done: (PullImportFlow) -> Bool) async throws -> PublicStation {
        let station = try await openScene(scene)
        station.importPulls(try #require(PublicFixture.pullsLink(named: scene.link.extras["paste"] ?? "")))
        for _ in 0..<200 where !done(station.pullImport) {
            try await Task.sleep(for: .milliseconds(50))
        }
        return station
    }

    @Test func aReadPreviewsOnlyWhatTheArchiveLacksThenAddsIt() async throws {
        let station = try await read(.pullsImport) { !$0.isReading }
        let board = PullsImportBoard(station.pullImport, inputs: station.inputs)

        #expect(board.title == "Read 140 pulls")
        #expect(board.meta == "Jun 4 – Dec 2")
        #expect(board.columns.map { "\($0.title) \($0.figure) \($0.detail)" }
            == ["Agent 62 Guaranteed", "W-Engine 12 75/25 open", "Bangboo 52 of 80", "Standard 41 of 90"])
        #expect(board.change.map { "\($0.title) · \($0.detail)" }
            == "64 new since your archive · 1 S-rank · Lycaon, Nov 14, lost the 50/50")
        #expect(board.key == .add("Add 64 to my archive"))
        #expect(PullsBoard(station.inputs).readout == "84 PULLS · PITY 79 · 50/50")
        guard case .preview(let link, let summary) = station.pullImport else {
            Issue.record("No preview")
            return
        }
        let elsewhere = PullImportFlow.reading(link: link, state: .validating, progress: .init())
            .on(.importer(.completed(summary), selected: GameUID(rawValue: "1300000001")))
        #expect(elsewhere == .otherUID(link: link, summary: summary))
        #expect(elsewhere.on(.youAdd) == elsewhere)

        await station.addImportedPulls()

        #expect(PullsImportBoard(station.pullImport, inputs: station.inputs).title == "Added 64 pulls")
        #expect(station.inputs.archive.pulls.history(of: fixtureRole.uid).records(on: .exclusive).count == 548)
        let pulls = PullsBoard(station.inputs)
        #expect(pulls.readout == "84 PULLS · PITY 62 · GUAR.")
        #expect(pulls.pitySource == "Signal Search · Dec 4")
    }

    @Test func aLongReadShowsItsPageAndHowFarBackItReached() async throws {
        let station = try await read(.pullsImportFetching) {
            if case .reading(_, .fetching(.exclusive, 14, _), _) = $0 { true } else { false }
        }
        let board = PullsImportBoard(station.pullImport, inputs: station.inputs)

        #expect(board.title == "Fetching page 14")
        #expect(board.meta == "260 pulls read")
        #expect(board.progress.map { [$0.newest, $0.reached, $0.oldest] } == ["Dec 2", "Back to Aug 9", "Jun 4"])
        #expect(board.rows.map { "\($0.title) \($0.state)" }
            == ["Exclusive Page 14", "W-Engine Next", "Standard Waiting", "Bangboo Waiting"])
        #expect(board.key == .stop)

        station.stopImport()
        #expect(station.pullImport == .idle)
    }

    @Test func anExpiredLinkAsksForAFreshOne() async throws {
        let station = try await read(.pullsImportExpired) { !$0.isReading }
        let board = PullsImportBoard(station.pullImport, inputs: station.inputs)

        #expect(board.title == "Link expired")
        #expect(board.steps.count == 3)
        #expect(board.key == .paste("Paste a new link"))
        #expect(board.footnote == "Nothing imported. History and pity unchanged.")
    }

    @Test func aWrongLinkListsWhatItLacks() async throws {
        let station = try await read(.pullsImportBadLink) { !$0.isReading }
        let board = PullsImportBoard(station.pullImport, inputs: station.inputs)

        #expect(board.title == "Not a Signal Search link")
        #expect(board.field == "hoyolab.com/article/31884207")
        #expect(board.checks.map { "\($0.name) \($0.found)" }
            == ["hoyoverse.com false", "authkey= false", "game_biz=nap_global false"])
        #expect(board.key == .paste("Paste again"))
    }

    @Test func anAccountWithNoPullsChangesNothing() async throws {
        let station = try await read(.pullsImportEmpty) { !$0.isReading }
        let board = PullsImportBoard(station.pullImport, inputs: station.inputs)

        #expect(board.title == "Read 0 pulls")
        #expect(board.change?.title == "Nothing to change")
        #expect(board.columns.map(\.figure) == ["0", "0", "0", "0"])
        #expect(board.key == .done)
        #expect(station.inputs.archive.pulls.history(of: fixtureRole.uid).isEmpty)
    }
}
