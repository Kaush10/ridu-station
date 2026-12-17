import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct EventsCeremonyTests {
    private static let now = PublicFixture.at(day: 4, hour: 9, minute: 41)

    private static var sampleCodes: [EventsBoard.Code] {
        [
            EventsBoard.Code(
                code: "FINALITY34",
                rewards: [PublicReward("Polychrome ×100"), PublicReward("Senior Investigator Log ×2")],
                expires: PublicFixture.at(day: 7, hour: 23, minute: 59),
                status: .new(CodeRedemption(accountLinked: true))
            ),
            EventsBoard.Code(
                code: "NEWERIDU34",
                rewards: [PublicReward("Polychrome ×100"), PublicReward("Dennies ×30,000")],
                expires: PublicFixture.at(day: 11, hour: 23, minute: 59),
                status: .new(CodeRedemption(accountLinked: true))
            ),
            EventsBoard.Code(
                code: "PROXYNET34",
                rewards: [PublicReward("Polychrome ×100"), PublicReward("W-Engine Energy Module ×3")],
                expires: PublicFixture.at(day: 11, hour: 23, minute: 59),
                status: .new(CodeRedemption(accountLinked: true))
            ),
        ]
    }

    @Test func ceremonyHappyPathReachesAfterglowWithExactTotalsAndIdempotentPlannerAdd() {
        var ceremony = EventsCeremony.begin(codes: Self.sampleCodes, version: "3.4")
        #expect(ceremony.stage == .sealed)
        #expect(ceremony.tickets.map(\.kicker) == [
            "01 · v3.4 SPECIAL PROGRAM",
            "02 · v3.4 SPECIAL PROGRAM",
            "03 · v3.4 SPECIAL PROGRAM",
        ])
        #expect(EventsCeremony.estimatedSeconds(for: 3) == 11)
        #expect(EventsCeremony.bonusItemCount(in: Self.sampleCodes) == 3)

        ceremony.breakSeal()
        #expect(ceremony.stage == .breakingSeal)

        ceremony.startSending(index: 0)
        ceremony.recordAnswer(index: 0, phase: .redeemed, at: Self.now)
        if case .conveyor(let first) = ceremony.stage {
            #expect(first.redeemedPolychromes == 100)
            #expect(first.eligibleTotalPolychromes == 300)
            #expect(first.bulbStates == [.lit, .unlit, .unlit])
        } else {
            Issue.record("Expected conveyor stage after first code")
        }

        ceremony.beginCooldown(nextIndex: 1, duration: 5.5)
        ceremony.updateCooldown(remaining: 3.2)
        if case .conveyor(let waiting) = ceremony.stage {
            #expect(waiting.isWaitingCooldown)
            #expect(waiting.bulbStates == [.lit, .arming, .unlit])
            #expect(waiting.previousTicket?.code == "FINALITY34")
            #expect(waiting.currentTicket?.code == "NEWERIDU34")
            #expect(waiting.nextTicket?.code == "PROXYNET34")
        } else {
            Issue.record("Expected cooldown conveyor stage")
        }

        ceremony.recordAnswer(index: 1, phase: .redeemed, at: Self.now)
        ceremony.recordAnswer(index: 2, phase: .redeemed, at: Self.now)
        ceremony.enterPayoff()
        if case .conveyor(let payoff) = ceremony.stage {
            #expect(payoff.subphase == .payoff)
            #expect(payoff.redeemedPolychromes == 300)
            #expect(payoff.bulbStates == [.lit, .lit, .lit])
        } else {
            Issue.record("Expected payoff conveyor stage")
        }

        let finished = ceremony.finish(at: Self.now)
        #expect(finished)
        if case .afterglow(let afterglow) = ceremony.stage {
            #expect(afterglow.totalPolychromes == 300)
            #expect(afterglow.formattedPulls == "1.9")
            #expect(afterglow.tickets.count == 3)
            #expect(afterglow.bonusItems.count == 3)
            #expect(afterglow.addedToPlanner == false)
        } else {
            Issue.record("Expected afterglow stage")
        }

        let firstAdd = ceremony.markAddedToPlanner()
        let secondAdd = ceremony.markAddedToPlanner()
        #expect(firstAdd == 300)
        #expect(secondAdd == nil)

        let wallet = PullWallet(polychromes: 12_480, encryptedMasterTapes: 6, masterTapes: 14, boopons: 28)!
        let updated = EventsCeremony.applyWalletAddition(wallet: wallet, amount: 300)
        #expect(updated.polychromes == 12_780)
        #expect(updated.encryptedMasterTapes == 6)

        let fresh = EventsCeremony.applyWalletAddition(wallet: nil, amount: 300)
        #expect(fresh.polychromes == 300)
    }

    @Test func alreadyUsedAndExpiredBranchAdjustsEligibleTallyAndContinues() {
        var ceremony = EventsCeremony.begin(codes: Self.sampleCodes, version: "3.4")
        ceremony.recordAnswer(index: 0, phase: .redeemed, at: Self.now)
        ceremony.recordAnswer(index: 1, phase: .alreadyRedeemed, at: Self.now)

        if case .conveyor(let used) = ceremony.stage {
            #expect(used.redeemedPolychromes == 100)
            #expect(used.eligibleTotalPolychromes == 200)
            #expect(used.bulbStates == [.lit, .skipped, .unlit])
            #expect(used.isAlreadyUsedOrExpired)
        } else {
            Issue.record("Expected conveyor stage on already-used branch")
        }

        ceremony.recordAnswer(index: 2, phase: .expired, at: Self.now)
        let finished = ceremony.finish(at: Self.now)
        #expect(finished)
        if case .afterglow(let afterglow) = ceremony.stage {
            #expect(afterglow.totalPolychromes == 100)
            #expect(afterglow.tickets.map(\.code) == ["FINALITY34"])
        } else {
            Issue.record("Expected afterglow with single accepted ticket")
        }
    }

    @Test func zeroAcceptedCodesHaltsWithoutAfterglow() {
        var ceremony = EventsCeremony.begin(codes: Self.sampleCodes, version: "3.4")
        ceremony.recordAnswer(index: 0, phase: .alreadyRedeemed, at: Self.now)
        ceremony.recordAnswer(index: 1, phase: .expired, at: Self.now)
        ceremony.recordAnswer(index: 2, phase: .alreadyRedeemed, at: Self.now)

        let finished = ceremony.finish(at: Self.now)
        #expect(finished == false)
        if case .halted(let conveyor) = ceremony.stage {
            #expect(conveyor.redeemedPolychromes == 0)
            #expect(conveyor.hasAnyAccepted == false)
        } else {
            Issue.record("Expected halted stage when zero codes land")
        }
    }

    private static func interrupted() -> EventsCeremony {
        var run = EventsCeremony.begin(codes: sampleCodes, version: nil)
        run.recordAnswer(index: 0, phase: .redeemed, at: now)
        run.recordAnswer(index: 1, phase: .failed(.offline), at: now)
        run.finish(at: now)
        return run
    }

    @Test func aRetryCarriesTheUnsavedRewardAndCreditsEverythingOnce() {
        var retry = EventsCeremony.begin(codes: Array(Self.sampleCodes.dropFirst()), version: nil,
                                         continuing: Self.interrupted())
        #expect(retry.tickets.map(\.code) == ["FINALITY34", "NEWERIDU34", "PROXYNET34"])
        #expect(retry.tickets.map(\.outcome) == [.accepted(at: Self.now), .pending, .pending])

        retry.startSending(index: 1)
        let during = CodeReceipt(retry)
        #expect(during.amount == 100)
        #expect(during.progressLabel == "Redeeming 2 of 3")

        retry.recordAnswer(index: 1, phase: .redeemed, at: Self.now)
        retry.recordAnswer(index: 2, phase: .redeemed, at: Self.now)
        retry.finish(at: Self.now)
        #expect(CodeReceipt(retry).caption == "3 of 3 redeemed")
        #expect(retry.markAddedToPlanner() == 300)
        #expect(retry.markAddedToPlanner() == nil)
    }

    @Test func aRetryAfterSavingCreditsOnlyWhatItEarns() {
        var first = Self.interrupted()
        #expect(first.markAddedToPlanner() == 100)
        var retry = EventsCeremony.begin(codes: Array(Self.sampleCodes.dropFirst()), version: nil, continuing: first)
        #expect(retry.tickets.map(\.code) == ["NEWERIDU34", "PROXYNET34"])
        retry.recordAnswer(index: 0, phase: .redeemed, at: Self.now)
        retry.recordAnswer(index: 1, phase: .redeemed, at: Self.now)
        retry.finish(at: Self.now)
        #expect(retry.markAddedToPlanner() == 200)
    }

    @Test func repeatedFailedRetriesKeepTheUnsavedRewardWithoutAskingForItsCodeAgain() {
        var run = Self.interrupted()
        for _ in 0..<2 {
            run = EventsCeremony.begin(codes: Self.sampleCodes, version: nil, continuing: run)
            #expect(run.tickets.map(\.outcome) == [.accepted(at: Self.now), .pending, .pending])
            run.recordAnswer(index: 1, phase: .failed(.offline), at: Self.now)
            run.finish(at: Self.now)
            let receipt = CodeReceipt(run)
            #expect(receipt.interrupted)
            #expect(receipt.caption == "1 of 3 redeemed")
            #expect(receipt.credit?.totalPolychromes == 100)
        }
        #expect(run.markAddedToPlanner() == 100)
    }

    @Test func queueRunCeremonyDrivesRealStationAndUpdatesPullPlannerWalletOnce() async throws {
        let base = try PublicFixture.services(for: .eventsCodesSealed)
        let sceneRouter = PublicFixture.router(PublicFixtureScene.eventsCodesSealed.setup.files)
        let router: @Sendable (URLRequest) -> FixtureReply? = { request in
            if request.url?.host() == EventsRedeemTests.redeemHost {
                let code = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?
                    .first { $0.name == "cdkey" }?.value ?? ""
                return code == "NEWERIDU34" ? EventsRedeemTests.retcode(-2017) : EventsRedeemTests.retcode(0)
            }
            return sceneRouter(request)
        }
        let services = PublicServices(storeFolder: base.storeFolder, vault: base.vault,
                                      session: PublicFixtureProtocol.session(answering: router), now: base.now,
                                      eventsFeed: base.eventsFeed, bannersAPI: base.bannersAPI, catalogURL: base.catalogURL,
                                      fallbackRegion: base.fallbackRegion, loadGate: base.loadGate, saveGate: base.saveGate)
        let station = PublicStation(services: services)
        await station.start()

        let board = EventsBoard(station.inputs)
        #expect(board.codes.waiting.count == 3)
        let queue = station.redeemQueue
        queue.spacing = .milliseconds(5)

        await queue.runCeremony(codes: board.codes.waiting, version: board.version?.number, with: station)

        #expect(queue.payoffSuccessPulse == 1)
        #expect(queue.payoffWarningPulse == 0)
        if case .afterglow(let afterglow) = queue.ceremony?.stage {
            #expect(afterglow.totalPolychromes == 200)
            #expect(afterglow.tickets.map(\.code) == ["FINALITY34", "PROXYNET34"])
        } else {
            Issue.record("Expected afterglow after mixed 2-of-3 ceremony")
        }

        let uid = try #require(station.inputs.uid)
        #expect(station.inputs.archive.plans.planner(of: uid).wallet?.polychromes == 12_480)

        await queue.addAfterglowToPlanner(with: station)
        #expect(station.inputs.archive.plans.planner(of: uid).wallet?.polychromes == 12_680)

        await queue.addAfterglowToPlanner(with: station)
        #expect(station.inputs.archive.plans.planner(of: uid).wallet?.polychromes == 12_680)
    }

    @Test(arguments: [false, true])
    func retryingAnInterruptedRunCreditsEachRewardOnce(savingFirst: Bool) async throws {
        let station = try await openScene(.eventsCodesSealed)
        let queue = station.redeemQueue
        queue.spacing = .zero
        let uid = station.inputs.uid
        let before = try #require(station.inputs.archive.plans.planner(of: uid).wallet).polychromes
        var sent: [String] = []
        await queue.runCeremony(codes: Self.sampleCodes, version: nil, now: station.now) { code in
            sent.append(code.rawValue)
            return sent.count == 1 ? .redeemed : .failed(.offline)
        }
        if savingFirst { await queue.addAfterglowToPlanner(with: station) }

        let remaining = try CodeReceipt(#require(queue.ceremony)).remaining(in: station.eventsBoard.codes)
        await queue.runCeremony(codes: remaining.sendableEntries, version: nil, now: station.now) { code in
            sent.append(code.rawValue)
            return .redeemed
        }
        #expect(sent == ["FINALITY34", "NEWERIDU34", "NEWERIDU34", "PROXYNET34"])
        #expect(try CodeReceipt(#require(queue.ceremony)).amount == (savingFirst ? 200 : 300))

        await queue.addAfterglowToPlanner(with: station)
        await queue.addAfterglowToPlanner(with: station)
        #expect(station.inputs.archive.plans.planner(of: uid).wallet?.polychromes == before + 300)
    }

    @Test func aFailedRetryKeepsTheUnsavedRewardButDoesNotCelebrateIt() async throws {
        let station = try await openScene(.eventsCodesSealed)
        let queue = station.redeemQueue
        queue.spacing = .zero
        var sent = 0
        await queue.runCeremony(codes: Self.sampleCodes, version: nil, now: station.now) { _ in
            sent += 1
            return sent == 1 ? .redeemed : .failed(.offline)
        }
        await queue.runCeremony(codes: Array(Self.sampleCodes.dropFirst()), version: nil, now: station.now) { _ in
            .failed(.offline)
        }
        #expect(try CodeReceipt(#require(queue.ceremony)).credit?.totalPolychromes == 100)
        #expect(queue.payoffSuccessPulse == 1)
        #expect(queue.payoffWarningPulse == 1)
    }

    @Test func aRetryCannotStartWhileItsRewardIsSaving() async throws {
        let station = try await openScene(.eventsCodesSealed)
        let queue = station.redeemQueue
        queue.spacing = .zero
        let uid = station.inputs.uid
        let before = try #require(station.inputs.archive.plans.planner(of: uid).wallet).polychromes
        await queue.runCeremony(codes: Array(Self.sampleCodes.prefix(1)), version: nil, now: station.now) { _ in .redeemed }
        let save = Task { await queue.addAfterglowToPlanner(with: station) }
        await Task.yield()
        try #require(queue.isSavingReward)

        var sent = 0
        await queue.runCeremony(codes: Array(Self.sampleCodes.dropFirst()), version: nil, now: station.now) { _ in
            sent += 1
            return .redeemed
        }
        await save.value
        #expect(sent == 0)
        await queue.addAfterglowToPlanner(with: station)
        #expect(station.inputs.archive.plans.planner(of: uid).wallet?.polychromes == before + 100)
    }

    @Test func anAccountChangeNeverCarriesAnUnsavedRewardIntoTheNextRun() async throws {
        let station = try await openScene(.eventsCodesSealed)
        let queue = station.redeemQueue
        queue.spacing = .zero
        await queue.runCeremony(codes: Array(Self.sampleCodes.prefix(1)), version: nil, now: station.now) { _ in .redeemed }
        station.invalidateAccountWork(for: .none)
        await queue.runCeremony(codes: Array(Self.sampleCodes.suffix(1)), version: nil, now: station.now) { _ in .redeemed }
        #expect(queue.ceremony?.tickets.map(\.code) == ["PROXYNET34"])
        #expect(try CodeReceipt(#require(queue.ceremony)).credit?.totalPolychromes == 100)
    }

    @Test func failedRewardWriteKeepsCreditAvailableForOneRetry() async throws {
        let station = try await openScene(.eventsCodesSealed)
        let queue = station.redeemQueue
        queue.spacing = .zero
        await queue.runCeremony(codes: Self.sampleCodes, version: nil, now: station.now) { _ in .redeemed }
        guard case .afterglow(let reward) = queue.ceremony?.stage else {
            Issue.record("Missing reward")
            return
        }
        let uid = station.inputs.uid
        let before = try #require(station.inputs.archive.plans.planner(of: uid).wallet).polychromes
        let file = station.services.storeFolder.appending(path: StationPublicStore.archiveFileName)
        let backup = file.appendingPathExtension("bak")
        try FileManager.default.moveItem(at: file, to: backup)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        await queue.addAfterglowToPlanner(with: station)
        #expect(station.writeError != nil)
        #expect(queue.ceremony?.stage == .afterglow(reward))
        #expect(queue.plannerFailurePulse == 1)
        try FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: backup, to: file)
        async let first: Void = queue.addAfterglowToPlanner(with: station)
        async let second: Void = queue.addAfterglowToPlanner(with: station)
        _ = await (first, second)
        #expect(station.inputs.archive.plans.planner(of: uid).wallet?.polychromes == before + reward.totalPolychromes)
        #expect(queue.plannerFailurePulse == 1)
    }

    @Test func queueRunCeremonyStopsOnRateLimitWithNoAfterglow() async throws {
        let sent = SentCodes()
        let station = try await EventsRedeemTests.station { code in
            sent.append(code)
            return EventsRedeemTests.retcode(-2016)
        }
        let board = EventsBoard(station.inputs)
        let queue = station.redeemQueue
        queue.spacing = .zero

        await queue.runCeremony(codes: board.codes.waiting, version: board.version?.number, with: station)

        #expect(sent.codes == ["FINALITY34"])
        #expect(queue.payoffWarningPulse == 1)
        #expect(queue.payoffSuccessPulse == 0)
        if case .halted = queue.ceremony?.stage {} else {
            Issue.record("Expected halted stage on rate-limit")
        }
    }

    @Test func eventsRailIncludesEveryRunningEventAndClaimsExcludeShopEvents() async throws {
        let station = try await openScene(.events)
        let board = EventsBoard(station.inputs)

        #expect(board.runningNow.map(\.id).sorted() == station.inputs.activeRunning.map(\.id).sorted())
        #expect(board.runningNow.contains { $0.name == "Lost in a Theatrical Dream" })
        #expect(board.activeBanners.map(\.name) == ["Champion's Return", "Frostbound Blade"])

        let allClaimed = EventsBoard(try await openScene(.eventsAllClaimed).inputs)
        #expect(allClaimed.lip == .green)
        #expect(allClaimed.allClaimed)
        #expect(!allClaimed.coming.days.isEmpty)

        let shopRow = PublicEventRow(
            id: "shop-test",
            name: "Filmgoer's Gratitude Gift",
            kind: .shop,
            starts: PublicFixture.at(day: 2, hour: 4, minute: 0),
            ends: PublicFixture.at(day: 8, hour: 3, minute: 59),
            rewards: ["Polychromes"],
            summary: "",
            cover: nil,
            isClaimed: false,
            isUrgent: false
        )
        #expect(shopRow.isClaimable == false)
    }

    @Test func eventArtworkAvoidsGIFAndCompanionStateBoundsLRU() {
        let gif = URL(string: "https://example.invalid/banner.gif")!
        let png = URL(string: "https://example.invalid/banner.png")!
        let fallback = URL(string: "https://example.invalid/version.jpg")!

        #expect(EventArtwork.isStatic(gif) == false)
        #expect(EventArtwork.isStatic(png) == true)

        let rowOne = PublicEventRow(
            id: "ev1",
            name: "Event One",
            kind: .minigame,
            starts: Self.now,
            ends: Self.now.addingTimeInterval(3600),
            rewards: [],
            summary: "",
            cover: gif,
            isClaimed: false,
            isUrgent: false
        )
        let missingRow = PublicEventRow(
            id: "missing",
            name: "Missing Event",
            kind: .minigame,
            starts: Self.now,
            ends: Self.now.addingTimeInterval(3600),
            rewards: [],
            summary: "",
            cover: gif,
            isClaimed: false,
            isUrgent: false
        )

        var companion = PublicCompanionState()
        companion.store(eventArtwork: [gif, png], for: "ev1", maxEntries: 2)
        #expect(companion.staticEventCover(for: rowOne, officialCovers: [gif], fallback: fallback) == png)
        #expect(companion.staticEventCover(for: missingRow, officialCovers: [gif], fallback: fallback) == fallback)

        companion.store(eventArtwork: [png], for: "ev2", maxEntries: 2)
        companion.store(eventArtwork: [png], for: "ev3", maxEntries: 2)
        #expect(companion.eventArtworkByID.count == 2)
        #expect(companion.eventArtworkByID["ev1"] == nil)
        #expect(companion.eventArtworkByID["ev2"] != nil)
        #expect(companion.eventArtworkByID["ev3"] != nil)
    }

    @Test func riduStrollFixtureResolvesAllFiveVerifiedStickerRolesAndFailsGracefullyOffline() async throws {
        let station = try await openScene(.eventsAllClaimed)
        await station.loadRiduStroll()

        for role in RiduStrollRole.allCases {
            let sticker = station.inputs.companion.sticker(for: role)
            #expect(sticker?.id == role.stickerID)
            #expect(station.inputs.companion.stickerURL(for: role) != nil)
        }

        let offline = PublicCompanionState()
        for role in RiduStrollRole.allCases {
            #expect(offline.stickerURL(for: role) == nil)
        }
    }
}
