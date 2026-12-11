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

    @Test func aGuestImportPreviewsInsteadOfFailingAsAnotherUID() async throws {
        let station = try await openScene(.pullsImport)
        station.importPulls(try #require(PublicFixture.pullsLink(named: "valid")))
        for _ in 0..<200 where station.pullImport.isReading {
            try await Task.sleep(for: .milliseconds(50))
        }
        guard case .preview(let link, let summary) = station.pullImport else {
            Issue.record("No preview")
            return
        }
        let reading = PullImportFlow.reading(link: link, state: .validating, progress: .init())
        #expect(reading.on(.importer(.completed(summary), selected: nil)) == .preview(link: link, summary: summary))
        #expect(reading.on(.importer(.completed(summary), selected: GameUID(rawValue: "1300000001")))
            == .otherUID(link: link, summary: summary))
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
            == ["Agent 62 Guaranteed", "W-Engine 12 75/25 open", "Bangboo 52 of 80", "Stable 41 of 90"])
        #expect(board.change.map { "\($0.title) · \($0.detail)" }
            == "64 new since your archive · 1 S-rank · Lycaon, Nov 14, lost the 50/50")
        #expect(board.key == .add("Add 64 to my archive"))
        #expect(await PullsBoard(station.inputs).overview.pity == "Pity 79 · 50/50")
        guard case .preview(let link, let summary) = station.pullImport else {
            Issue.record("No preview")
            return
        }
        let elsewhere = PullImportFlow.reading(link: link, state: .validating, progress: .init())
            .on(.importer(.completed(summary), selected: GameUID(rawValue: "1300000001")))
        #expect(elsewhere == .otherUID(link: link, summary: summary))
        #expect(elsewhere.on(.youAdd) == elsewhere)
        let mismatch = PullsImportBoard(elsewhere, inputs: station.inputs)
        #expect(mismatch.title == "Another account's UID")
        #expect(mismatch.key == .paste("Paste a new link"))

        await station.addImportedPulls()

        #expect(PullsImportBoard(station.pullImport, inputs: station.inputs).title == "Added 64 pulls")
        #expect(station.inputs.archive.pulls.history(of: fixtureRole.uid).records(on: .exclusive).count == 548)
        let pulls = await PullsBoard(station.inputs)
        #expect(pulls.overview.pity == "Pity 62 · Guaranteed")
        #expect(pulls.pitySource == "Synced · just now")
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
            == ["Exclusive Page 14", "W-Engine Next", "Stable Waiting", "Bangboo Waiting"])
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

        #expect(board.title == "Read 0 pulls in 6 months")
        #expect(board.change?.title == "Nothing to change")
        #expect(board.columns.map(\.figure) == ["0", "0", "0", "0"])
        #expect(board.key == .done)
        #expect(station.inputs.archive.pulls.history(of: fixtureRole.uid).isEmpty)
    }

    @Test func aGuestImportAutoCreatesUIDOnlyProfileAndMergesGuestScratchpad() async throws {
        let base = try PublicFixture.services(for: .todayColdStart)
        let sceneRouter = PublicFixture.router(PublicFixtureScene.todayColdStart.setup.files)
        var pullsSetup = PublicFixture.PullsSetup()
        pullsSetup.served = Array(PublicFixture.pullHistory.filter { $0.channel == .exclusive }.suffix(63).reversed())
        pullsSetup.uid = fixtureRole.uid.rawValue
        let setup = pullsSetup
        let session = PublicFixtureProtocol.session { request in
            if request.url?.host() == "public-operation-nap-sg.hoyoverse.com" {
                return request.url.flatMap(setup.reply(to:))
            }
            return sceneRouter(request)
        }
        let services = PublicServices(storeFolder: base.storeFolder, vault: base.vault, session: session,
                                      now: base.now, eventsFeed: base.eventsFeed, bannersAPI: base.bannersAPI,
                                      catalogURL: base.catalogURL, fallbackRegion: base.fallbackRegion,
                                      loadGate: base.loadGate, saveGate: base.saveGate, remoteArt: false,
                                      notifier: base.notifier, loadNotify: base.loadNotify, saveNotify: base.saveNotify,
                                      webPages: base.webPages, cloudKit: base.cloudKit)
        let station = PublicStation(services: services)
        await station.start()
        #expect(station.inputs.account == .none)

        let wallet = try #require(PullWallet(polychromes: 6_400, encryptedMasterTapes: 10))
        let lighter = try #require(PullTarget(agent: AgentID(1161), copy: .mindscape(0)))
        let eventID = "All-New Program@2026-12-02 15:00:00"
        await station.setWallet(wallet)
        await station.addTarget(lighter)
        await station.setClaimed(true, eventID: eventID)

        station.importPulls(try #require(PublicFixture.pullsLink(named: "valid")))
        for _ in 0..<200 where station.pullImport.isReading {
            try await Task.sleep(for: .milliseconds(50))
        }

        let preview = PullsImportBoard(station.pullImport, inputs: station.inputs)
        #expect(preview.title == "Read 63 pulls")
        #expect(preview.key == .add("Add 63 to my archive"))
        #expect(preview.footnote.contains(fixtureRole.uid.rawValue))

        await station.addImportedPulls()

        #expect(station.inputs.account == .uidOnly(GameRole(uid: fixtureRole.uid, region: .america, nickname: "Proxy", level: 0)))
        #expect(station.inputs.uid == fixtureRole.uid)
        #expect(station.inputs.archive.profiles.selectedUID == fixtureRole.uid)
        #expect(station.inputs.archive.pulls.history(of: fixtureRole.uid).records.count == 63)
        let board = await PullsBoard(station.inputs)
        #expect(board.overview.pity == "Pity 62 · Guaranteed")
        #expect(board.targets.map(\.target) == [lighter])
        #expect(board.pitySource == "Synced · just now")
        #expect(station.inputs.archive.claims.claimedEventIDs(of: fixtureRole.uid) == [eventID])
        #expect(AccountBoard(station.inputs).header?.title == "Proxy")
    }
}

@MainActor
struct PullsHistoryAndSyncTests {
    @Test func aColdArchiveHasFourPityChannelsAndAnEmptyTimeline() async throws {
        let station = try await openScene(.pullsColdStart)
        let history = PullsHistoryBoard(station.inputs, channel: .stable)
        let idle = PullsImportBoard(station.pullImport, inputs: station.inputs)

        #expect(history.sync.timestamp == "Never synced")
        #expect(history.sync.pity.map(\.channel) == [.exclusive, .wEngine, .bangboo, .stable])
        #expect(history.sync.pity.map(\.pity) == [0, 0, 0, 0])
        #expect(history.rowsTitle == "S-Rank Timeline")
        #expect(history.rows.isEmpty)
        #expect(history.sync.confirmation == nil)
        #expect(idle.key == .paste("Paste link"))
        #expect(idle.steps.count == 3)
        #expect(idle.footnote == "Read once, never saved.")
    }

    @Test func aLaunchRouteCanStartSyncBeforeTheArchiveReachesTheScreen() async throws {
        let station = try PublicStation(services: PublicFixture.services(for: .pullsImport))
        station.importPulls(try #require(PublicFixture.pullsLink(named: "valid")))
        await station.start()
        for _ in 0..<200 where station.pullImport.isReading {
            try await Task.sleep(for: .milliseconds(20))
        }

        let preview = PullsImportBoard(station.pullImport, inputs: station.inputs)
        #expect(preview.title == "Read 140 pulls")
        #expect(preview.key == .add("Add 64 to my archive"))
    }

    @Test func savingAReadShowsAnInlineReceiptAfterClosingTheSheet() async throws {
        let station = try await openScene(.pullsImport)
        station.importPulls(try #require(PublicFixture.pullsLink(named: "valid")))
        for _ in 0..<200 where station.pullImport.isReading {
            try await Task.sleep(for: .milliseconds(20))
        }
        let wallet = station.inputs.archive.plans.planner(of: station.inputs.uid).wallet
        let preview = PullsHistoryBoard(station.inputs, channel: .exclusive, receipt: station.pullSyncReceipt)
        #expect(preview.sync.confirmation == nil)

        await station.addImportedPulls()
        station.closeImport()
        let saved = PullsHistoryBoard(station.inputs, channel: .exclusive, receipt: station.pullSyncReceipt)
        #expect(station.pullImport == .idle)
        #expect(saved.sync.confirmation == "Added 64 pulls to your archive")
        #expect(saved.sync.pity.map(\.pity) == [62, 12, 52, 41])
        #expect(saved.sync.lastSync == station.inputs.now)
        #expect(saved.sync.timestamp == "Synced · just now")
        #expect(saved.sync.pity.map(\.hardPity) == [90, 80, 80, 90])
        #expect(station.inputs.archive.plans.planner(of: station.inputs.uid).wallet == wallet)
        let receipt = try #require(station.pullSyncReceipt)
        let archive = try JSONDecoder().decode(PublicArchive.self, from: JSONEncoder().encode(station.inputs.archive))
        #expect(archive.pulls.lastSyncedAt(for: receipt.uid) == station.inputs.now)
        var guest = station.inputs
        guest.account = .none
        #expect(PullsHistoryBoard(guest, channel: .exclusive, receipt: receipt).sync.confirmation == nil)
    }
}
