import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct PullImportFlowTests {
    private let pasted = PullImportFlow.Source("https://public-operation-nap-sg.hoyoverse.com/path"
        + "?authkey=fixture&game_biz=nap_global")

    @Test func aPasteKeepsOnlyValidationFlags() {
        let differentLink = PullImportFlow.Source("https://name:pass@hoyoverse.com/anything"
            + "?authkey=another-fixture&game_biz=nap_global#fragment")
        #expect(pasted == differentLink)
        #expect(pasted.checks.map(\.found) == [true, true, true])
        #expect(PullImportFlow.Source("https://www.hoyolab.com/article/31884207").checks.map(\.found)
            == [false, false, false])
        #expect(PullImportFlow.Source("not a link").checks.allSatisfy { !$0.found })
    }

    @Test func stoppingOrClosingForgetsTheRead() {
        let reading = PullImportFlow.idle.on(.begin(pasted))
        #expect(reading.isReading)
        #expect(reading.on(.begin(pasted)) == reading)
        #expect(reading.on(.youStop) == .idle)
        #expect(reading.on(.youClose) == .idle)
        let failed = reading.on(.importer(.failed(.expiredAuthkey), selected: nil))
        #expect(failed == .failed(source: pasted, error: .expiredAuthkey))
        #expect(failed.on(.begin(pasted)).isReading)
        #expect(reading.on(.importer(.failed(.emptyHistory), selected: nil)) == .nothingNew(source: pasted, summary: nil))
    }
}

@MainActor
struct PullsImportSheetTests {
    private func waitForRead(_ station: PublicStation, until done: (PullImportFlow) -> Bool) async throws {
        for _ in 0..<400 {
            if done(station.pullImport) { return }
            try await Task.sleep(for: .milliseconds(25))
        }
        Issue.record("The read did not reach the expected state")
    }

    private func read(_ station: PublicStation, _ link: String = "valid",
                      until done: (PullImportFlow) -> Bool = { !$0.isReading }) async throws {
        station.importPulls(try #require(PublicFixture.pullsLink(named: link)))
        try await waitForRead(station, until: done)
    }

    @Test(arguments: [false, true])
    func switchingProxyClearsTheReadOrReviewWithoutSaving(inReview: Bool) async throws {
        let station = try await openScene(inReview ? .pullsImport : .pullsImportFetching)
        let other = try await addSecondProfile(to: station)
        let before = station.inputs.archive.pulls
        if inReview {
            try await read(station)
            guard case .preview = station.pullImport else {
                Issue.record("Expected a pending import review")
                return
            }
        } else {
            try await read(station, "hold") {
                if case .reading(_, .fetching(.exclusive, 2, _), _) = $0 { true } else { false }
            }
        }

        await station.selectProfile(other)
        #expect(station.inputs.uid == other)
        #expect(station.pullImport == .idle)
        await station.addImportedPulls()
        await station.selectProfile(fixtureRole.uid)
        #expect(station.inputs.uid == fixtureRole.uid)
        #expect(station.pullImport == .idle)
        #expect(station.inputs.archive.pulls == before)
    }

    @Test func fileImportWaitsForReviewAndNeverClaimsAServerSync() async throws {
        let station = try await openScene(.pullsImport)
        let before = station.inputs.archive
        let uid = fixtureRole.uid
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: file) }
        let json = """
        {"info":{"version":"v4.2"},"nap":[{"uid":"1000000042","timezone":0,"list":[
        {"id":"1795141725000205100","gacha_type":"3","item_id":"12001",
        "name":"[Lunar] Pleniluna","rank_type":"2","time":"2026-11-19 21:28:45"},
        {"id":"1795141725000205101","gacha_type":"102","item_id":"1091",
        "name":"Miyabi","rank_type":"4","time":"2026-11-19 21:28:46"}]}]}
        """
        try Data(json.utf8).write(to: file)
        station.importPullFile(file)
        try await waitForRead(station) { !$0.isReading }
        let preview = PullsImportBoard(station.pullImport, inputs: station.inputs)
        #expect(preview.figure == 1)
        #expect(preview.message?.hasPrefix("1 rerun pull excluded") == true)
        #expect(!preview.showsLink)
        #expect(preview.account == "•••• 0042")
        #expect(station.inputs.archive.pulls == before.pulls)
        await station.addImportedPulls()
        let saved = station.inputs.archive
        #expect(PullsImportBoard(station.pullImport, inputs: station.inputs).message == preview.message)
        #expect(saved.pulls.history(of: uid).contains(PullID(rawValue: 1795141725000205100)))
        #expect(saved.pulls.lastSyncedAt(for: uid) == before.pulls.lastSyncedAt(for: uid))
        #expect(saved.plans == before.plans)
        station.importPullFile(file)
        try await waitForRead(station) { !$0.isReading }
        #expect(PullsImportBoard(station.pullImport, inputs: station.inputs).title == "Already imported")
        #expect(station.inputs.archive.pulls == saved.pulls)
        try Data("{}".utf8).write(to: file)
        station.importPullFile(file)
        try await waitForRead(station) { !$0.isReading }
        #expect(PullsImportBoard(station.pullImport, inputs: station.inputs).title == "Couldn’t import file")
        #expect(station.inputs.archive.pulls == saved.pulls)
        station.importPullFile(file)
        station.closeImport()
        await Task.yield()
        #expect(station.pullImport == .idle)
    }

    @Test func aFileThatAddsPullsInsideAServedStreakIsRefusedOnSaveAndBeforeReview() async throws {
        let station = try await openScene(.pullsImport)
        let uid = fixtureRole.uid
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: file) }
        let json = """
        {"info":{"version":"v4.2"},"nap":[{"uid":"1000000042","timezone":0,"list":[
        {"id":"1795141725000205150","gacha_type":"2","item_id":"12001",
        "name":"[Lunar] Pleniluna","rank_type":"2","time":"2026-11-19 21:28:46"}]}]}
        """
        try Data(json.utf8).write(to: file)
        station.importPullFile(file)
        try await waitForRead(station) { !$0.isReading }
        #expect(PullsImportBoard(station.pullImport, inputs: station.inputs).header == "Review import")

        // A server read lands while the file waits for review.
        let evidence = """
        {"histories":{},"pityEvidence":{"1000000042":{"2001":
        {"newest":"1795141725000205200","sRank":"1795141725000205100","pullsSinceS":1}}}}
        """
        var store = try JSONDecoder().decode(PullHistoryStore.self, from: Data(evidence.utf8))
        let time = Date(timeIntervalSince1970: 1_795_141_725)
        store.merge([PullRecord(id: PullID(rawValue: 1795141725000205100), channel: .exclusive, itemID: 1021,
                                name: "Nekomata", kind: .agent, rarity: .s, time: time),
                     PullRecord(id: PullID(rawValue: 1795141725000205200), channel: .exclusive, itemID: 12001,
                                name: "[Lunar] Pleniluna", kind: .wEngine, rarity: .b,
                                time: time.addingTimeInterval(2))], for: uid)
        let served = store
        let wrote = await station.write { (archive: inout PublicArchive) throws(PublicArchiveError) in
            archive.pulls = served
        }
        #expect(wrote)

        let refusal = "Some pulls in this file don't match the ones already saved. Nothing was imported."
        await station.addImportedPulls()
        #expect(station.pullImport == .fileError(refusal))
        #expect(station.inputs.archive.pulls == served)
        #expect(station.writeError == nil)

        station.closeImport()
        station.importPullFile(file)
        try await waitForRead(station) { !$0.isReading }
        #expect(station.pullImport == .fileError(refusal))
        #expect(station.inputs.archive.pulls == served)
    }

    @Test func previewAndSaveReportActualCountsWithoutChangingPlan() async throws {
        let station = try await openScene(.pullsImport)
        let uid = fixtureRole.uid
        let plans = station.inputs.archive.plans
        #expect(station.inputs.archive.pulls.history(of: uid).records(on: .exclusive).count == 484)

        try await read(station)
        let board = PullsImportBoard(station.pullImport, inputs: station.inputs)
        #expect(board.header == "Review import")
        #expect(board.figure == 64)
        #expect(board.rows.map(\.detail) == ["64", "0", "0", "0"])
        #expect(board.account == "•••• 0042")
        #expect(board.key == .add("Save 64 pulls"))
        #expect(board.handoff?.title == "History only")
        #expect(board.handoff?.offersReview == false)
        #expect(station.inputs.archive.plans == plans)
        #expect(station.inputs.archive.pulls.history(of: uid).records(on: .exclusive).count == 484)

        await station.addImportedPulls()

        let receipt = PullsImportBoard(station.pullImport, inputs: station.inputs)
        #expect(receipt.header == "Import complete")
        #expect(receipt.figure == 64)
        #expect(receipt.meta == "1 channel")
        #expect(receipt.handoff?.title == "Agent pity differs from Plan")
        #expect(receipt.handoff?.offersReview == true)
        #expect(station.inputs.archive.plans == plans)
        #expect(station.inputs.archive.pulls.history(of: uid).records(on: .exclusive).count == 548)

        station.closeImport()
        #expect(station.pullImport == .idle)
        #expect(station.pullSyncReceipt == .init(uid: uid, count: 64))
        let store = try #require(station.store)
        let persisted = try StationPublicStore(folder: store.folder)
        let archive = await persisted.archive
        #expect(archive.plans == plans)
        #expect(archive.pulls.lastSyncedAt(for: uid) == station.inputs.now)
        #expect(archive.pulls.history(of: uid).records(on: .exclusive).count == 548)
        var reopened = station.inputs
        reopened.archive = archive
        let history = PullsHistoryBoard(reopened, channel: .exclusive)
        #expect(history.pity == 62)
        #expect(history.next == .guaranteed("Agent"))
    }

    @Test func repeatingAnImportRecordsTheCheckWithoutWritingPlan() async throws {
        let station = try await openScene(.pulls)
        let uid = fixtureRole.uid
        let archive = station.inputs.archive
        #expect(PullsHistoryBoard(station.inputs, channel: .exclusive).next == .unverified)

        try await read(station)

        let board = PullsImportBoard(station.pullImport, inputs: station.inputs)
        #expect(board.title == "Up to date")
        #expect(board.figure == 0)
        #expect(board.checkedAt != nil)
        #expect(board.key == .viewHistory)
        #expect(board.handoff?.title == "Plan matches History")
        #expect(board.handoff?.offersReview == false)
        #expect(station.inputs.archive.pulls.lastSyncedAt(for: uid) == station.inputs.now)
        #expect(station.inputs.archive.pulls.history(of: uid) == archive.pulls.history(of: uid))
        #expect(PullsHistoryBoard(station.inputs, channel: .exclusive).next == .guaranteed("Agent"))
        #expect(station.inputs.archive.plans == archive.plans)
        #expect(station.pullSyncReceipt == nil)
    }

    @Test func mismatchedUIDsAreMaskedAndCannotBeSaved() async throws {
        let station = try await openScene(.pullsImport)
        let otherUID = try #require(GameUID(rawValue: "1300000001"))
        let other = GameRole(uid: otherUID, region: .america, nickname: "Other", level: 0)
        _ = await station.write { (archive: inout PublicArchive) throws(PublicArchiveError) in
            archive.profiles.upsert(other, linkedAccount: nil)
            try archive.profiles.select(otherUID)
        }
        let before = station.inputs.archive

        try await read(station)

        let board = PullsImportBoard(station.pullImport, inputs: station.inputs)
        #expect(board.header == "Check account")
        #expect(board.title == "Different account")
        #expect(board.account == "•••• 0001")
        #expect(board.otherAccount == "•••• 0042")
        #expect(board.key == .paste("Paste a different link"))

        await station.addImportedPulls()
        #expect(station.inputs.archive.pulls == before.pulls)
        #expect(station.inputs.archive.plans == before.plans)
    }

    @Test func transferUpdatesOnlySelectedVerifiedChannels() async throws {
        let station = try await openScene(.pullsImport)
        let uid = fixtureRole.uid
        let pool = station.inputs.catalog.standardPool
        let before = station.inputs.archive.plans.planner(of: uid)

        try await read(station)
        await station.addImportedPulls()

        let archive = station.inputs.archive
        var saved = try JSONDecoder().decode(PublicArchive.self, from: JSONEncoder().encode(archive))
        #expect(saved.pulls.verifiedPity(on: .stable, for: uid, standardPool: pool)?.pulls == 41)
        // A later merge without server evidence must invalidate only its own channel.
        let extra = PullRecord(id: PullID(rawValue: .max), channel: .stable, itemID: 1011, name: "Anby",
                               kind: .agent, rarity: .a, time: try #require(saved.pulls.lastSyncedAt(for: uid)))
        saved.pulls.merge([extra], for: uid)
        let review = PullsPityTransfer(uid: uid, archive: saved, standardPool: pool)
        let agent = try #require(review.rows.first { $0.channel == .exclusive })
        #expect(agent.imported == GachaPity(pulls: 62, guaranteed: true))
        #expect(review.rows.first { $0.channel == .stable }?.imported == nil)
        #expect(await station.transferPullPity(review, channels: []) == false)
        #expect(await station.transferPullPity(review, channels: [.exclusive, .stable]) == false)
        #expect(station.inputs.archive.plans.planner(of: uid) == before)

        #expect(await station.transferPullPity(review, channels: [.exclusive]))
        let updated = station.inputs.archive.plans.planner(of: uid)
        #expect(updated.pity(on: .exclusive) == agent.imported)
        #expect(updated.pity[.exclusive]?.source == .signalSearch)
        #expect(updated.pity.filter { $0.key != .exclusive } == before.pity.filter { $0.key != .exclusive })
        #expect(updated.wallet == before.wallet)
        #expect(updated.plans == before.plans)
        #expect(updated.activePlanID == before.activePlanID)
    }

    private func handoff(_ station: PublicStation) -> PullsImportBoard.Handoff? {
        PullsImportBoard(station.pullImport, inputs: station.inputs).handoff
    }

    /// A pull saved without server evidence, which leaves its channel unverified.
    private func addUnverifiedPulls(on channels: [SignalChannel], to station: PublicStation) async throws {
        let uid = fixtureRole.uid
        let time = try #require(station.inputs.archive.pulls.lastSyncedAt(for: uid))
        let extra = channels.map { channel in
            PullRecord(id: PullID(rawValue: .max - UInt64(channel.rawValue)), channel: channel, itemID: 1011, name: "Anby",
                       kind: .agent, rarity: .a, time: time)
        }
        _ = await station.write { (archive: inout PublicArchive) throws(PublicArchiveError) in
            archive.pulls.merge(extra, for: uid)
        }
    }

    @Test func theReceiptSettlesOnceTheImportedPityIsCopied() async throws {
        let station = try await openScene(.pullsImport)
        try await read(station)
        await station.addImportedPulls()
        #expect(handoff(station)?.offersReview == true)

        let review = PullsPityTransfer(uid: fixtureRole.uid, archive: station.inputs.archive,
                                       standardPool: station.inputs.catalog.standardPool)
        #expect(review.offers.map(\.channel) == [.exclusive])
        #expect(await station.transferPullPity(review, channels: [.exclusive]))

        #expect(handoff(station)?.title == "Plan matches History")
        #expect(handoff(station)?.offersReview == false)
    }

    @Test func anUpToDateImportOffersVerifiedPityThatDiffersFromPlan() async throws {
        let station = try await openScene(.pulls)
        let edited = GachaPity(pulls: 20, guaranteed: false)
        _ = await station.updatePlanner { planner, now in planner.setPity(edited, on: .exclusive, at: now) }
        try await read(station)

        #expect(PullsImportBoard(station.pullImport, inputs: station.inputs).title == "Up to date")
        #expect(handoff(station)?.title == "Agent pity differs from Plan")
        #expect(handoff(station)?.detail == "Plan 20 · 50/50. History 62 · Guaranteed.")
        #expect(handoff(station)?.offersReview == true)
        #expect(station.inputs.archive.plans.planner(of: fixtureRole.uid).pity(on: .exclusive) == edited)

        _ = await station.updatePlanner { planner, now in
            planner.setPity(GachaPity(pulls: 3, guaranteed: false), on: .wEngine, at: now)
        }
        #expect(handoff(station)?.title == "Agent and W-Engine differ from Plan")
        _ = await station.updatePlanner { planner, now in planner.setPity(.fresh, on: .bangboo, at: now) }
        #expect(handoff(station)?.title == "3 channels differ from Plan")
    }

    @Test func unverifiedChannelsAreNeverOfferedOrCalledAMatch() async throws {
        let station = try await openScene(.pulls)
        try await read(station)

        try await addUnverifiedPulls(on: [.stable], to: station)
        _ = await station.updatePlanner { planner, now in planner.setPity(.fresh, on: .stable, at: now) }
        #expect(handoff(station)?.title == "Verified pity matches Plan")
        #expect(handoff(station)?.detail == "Unverified · Stable.")
        #expect(handoff(station)?.offersReview == false)

        try await addUnverifiedPulls(on: [.exclusive, .wEngine, .bangboo], to: station)
        #expect(handoff(station)?.title == "Pity unverified")
        #expect(handoff(station)?.offersReview == false)
    }

    @Test func aGuaranteeOnlyCountsAsADifferenceWhereTheChannelHasOne() async throws {
        let station = try await openScene(.pulls)
        try await read(station)

        await station.toggleGuarantee(on: .stable)
        #expect(handoff(station)?.title == "Plan matches History")
        await station.toggleGuarantee(on: .exclusive)
        #expect(handoff(station)?.detail == "Plan 62 · 50/50. History 62 · Guaranteed.")
    }

    @Test func staleReviewCannotOverwriteANewerManualEdit() async throws {
        let station = try await openScene(.pullsImport)
        let uid = fixtureRole.uid

        try await read(station)
        await station.addImportedPulls()

        let pool = station.inputs.catalog.standardPool
        let review = PullsPityTransfer(uid: uid, archive: station.inputs.archive, standardPool: pool)
        let edited = GachaPity(pulls: 56, guaranteed: false)
        _ = await station.updatePlanner { planner, now in
            planner.setPity(edited, on: .exclusive, at: now.addingTimeInterval(60))
        }

        #expect(await station.transferPullPity(review, channels: [.exclusive]) == false)
        #expect(station.inputs.archive.plans.planner(of: uid).pity(on: .exclusive) == edited)
        let updated = PullsPityTransfer(uid: uid, archive: station.inputs.archive, standardPool: pool)
        #expect(updated.rows.first { $0.channel == .exclusive }?.manualIsNewer == true)
    }

    @Test func aLongReadShowsItsPageAndHowFarBackItReached() async throws {
        let station = try await openScene(.pullsImportFetching)
        try await read(station, "hold") {
            if case .reading(_, .fetching(.exclusive, 14, _), _) = $0 { true } else { false }
        }
        let board = PullsImportBoard(station.pullImport, inputs: station.inputs)

        #expect(board.title == "Reading history…")
        #expect(board.figure == 260)
        #expect(board.progress.map { [$0.newest, $0.reached, $0.oldest] } == ["Dec 2", "Back to Aug 9", "Jun 4"])
        #expect(board.rows.map(\.detail) == ["Page 14", "Next", "Waiting", "Waiting"])
        #expect(board.key == .stop)

        station.stopImport()
        #expect(station.pullImport == .idle)
    }

    @Test func anExpiredLinkCanBeReplacedWithoutLeavingTheDrawer() async throws {
        let station = try await openScene(.pullsImportExpired)
        let history = station.inputs.archive.pulls
        try await read(station, "expired")

        let board = PullsImportBoard(station.pullImport, inputs: station.inputs)
        #expect(board.title == "Link expired")
        #expect(board.steps.count == 3)
        #expect(board.key == .paste("Paste a new link"))
        #expect(board.footnote == "No pulls were added.")
        #expect(station.inputs.archive.pulls == history)

        try await read(station)
        #expect(PullsImportBoard(station.pullImport, inputs: station.inputs).title == "Up to date")
    }

    @Test func aWrongLinkListsOnlyValidationChecks() async throws {
        let station = try await openScene(.pullsImportBadLink)
        try await read(station, "bad")
        let board = PullsImportBoard(station.pullImport, inputs: station.inputs)

        #expect(board.title == "Not a Signal Search link")
        #expect(board.showsLink)
        #expect(board.checks.map(\.found) == [false, false, false])
        #expect(board.key == .paste("Paste again"))
    }

    @Test func anAccountWithNoPullsChangesNothing() async throws {
        let station = try await openScene(.pullsImportEmpty)
        let archive = station.inputs.archive
        try await read(station, "empty")
        let board = PullsImportBoard(station.pullImport, inputs: station.inputs)

        #expect(board.title == "No pulls found")
        #expect(board.figure == 0)
        #expect(board.key == .viewHistory)
        #expect(station.inputs.archive.pulls == archive.pulls)
        #expect(station.inputs.archive.plans == archive.plans)
    }

    @Test func aGuestImportCreatesAProfileAndPreservesGuestPlanValues() async throws {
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
        await station.stepPity(on: .exclusive, by: 4)
        await station.setClaimed(true, eventID: eventID)
        let guest = station.inputs.archive.plans.planner(of: nil)

        try await read(station)
        let preview = PullsImportBoard(station.pullImport, inputs: station.inputs)
        #expect(preview.figure == 63)
        #expect(preview.key == .add("Save 63 pulls"))
        #expect(preview.account == "•••• 0042")

        await station.addImportedPulls()

        #expect(station.inputs.account == .uidOnly(GameRole(uid: fixtureRole.uid, region: .america, nickname: "Proxy", level: 0)))
        #expect(station.inputs.archive.profiles.selectedUID == fixtureRole.uid)
        #expect(station.inputs.archive.pulls.history(of: fixtureRole.uid).records.count == 63)
        #expect(station.inputs.archive.plans.planner(of: fixtureRole.uid) == guest)
        #expect(station.inputs.archive.claims.claimedEventIDs(of: fixtureRole.uid) == [eventID])
    }

    @Test func aLaunchRouteCanStartSyncBeforeTheArchiveReachesTheScreen() async throws {
        let station = try PublicStation(services: PublicFixture.services(for: .pullsImport))
        station.importPulls(try #require(PublicFixture.pullsLink(named: "valid")))
        await station.start()
        try await waitForRead(station) { !$0.isReading }

        let preview = PullsImportBoard(station.pullImport, inputs: station.inputs)
        #expect(preview.header == "Review import")
        #expect(preview.key == .add("Save 64 pulls"))
    }
}
