import Foundation
import StationCore
import Testing
@testable import StationPublicUI

@MainActor
struct GuestScratchpadTests {
    @Test func guestPullsPlannerMutationsPersistAcrossReloads() async throws {
        let services = try PublicFixture.services(for: .todayColdStart)
        let station = PublicStation(services: services)
        await station.start()
        #expect(station.inputs.uid == nil)

        let wallet = try #require(PullWallet(polychromes: 12_480, encryptedMasterTapes: 6, masterTapes: 4, boopons: 15))
        let lighter = try #require(PullTarget(agent: AgentID(1161), copy: .mindscape(0)))
        let miyabi = try #require(PullTarget(agent: AgentID(1091), copy: .mindscape(0)))
        let horizon = try #require(GameDay(year: 2026, month: 12, day: 20))

        await station.stepPity(on: .exclusive, by: 12)
        await station.toggleGuarantee(on: .exclusive)
        await station.setWallet(wallet)
        await station.setIncome(.interKnotPass)
        await station.setHorizon(horizon)
        await station.addTarget(lighter)
        await station.addTarget(miyabi)
        await station.moveTargets(fromOffsets: IndexSet(integer: 1), toOffset: 0)

        let board = await PullsBoard(station.inputs)
        #expect(board.overview.pity == "Pity 12 · Guaranteed")
        #expect(board.dials[0].pity == 12)
        #expect(board.dials[0].guaranteed)
        #expect(board.wallet.now == 84)
        #expect(board.wallet.plan == .interKnotPass)
        #expect(board.wallet.horizon == horizon)
        #expect(board.targets.map(\.target) == [miyabi, lighter])
        #expect(PublicRoot.pulls.sidebarFact(station.inputs) == StationShellFact(value: "Pity 12", tone: .quiet))

        let mark = try #require(PullsMarkPulled(station.inputs, target: miyabi))
        #expect(mark.current == 12)
        await station.markPulled(miyabi, pityAtPull: 22)

        let afterPull = await PullsBoard(station.inputs)
        #expect(afterPull.overview.pity == "Pity 0 · 50/50")
        #expect(afterPull.targets.map(\.target) == [lighter])

        await station.removeTargets([lighter])
        #expect(await PullsBoard(station.inputs).targets.isEmpty)

        await station.addTarget(lighter)
        await station.stepPity(on: .exclusive, by: 5)

        let reloaded = PublicStation(services: services)
        await reloaded.start()
        let persisted = await PullsBoard(reloaded.inputs)
        #expect(reloaded.inputs.uid == nil)
        #expect(persisted.overview.pity == "Pity 5 · 50/50")
        #expect(persisted.wallet.plan == .interKnotPass)
        #expect(persisted.wallet.horizon == horizon)
        #expect(persisted.targets.map(\.target) == [lighter])
    }

    @Test func guestEventClaimsPersistAcrossReloads() async throws {
        let services = try PublicFixture.services(for: .todayColdStart)
        let station = PublicStation(services: services)
        await station.start()
        #expect(station.inputs.uid == nil)
        #expect(EventsBoard(station.inputs).toClaim.count == 6)
        #expect(TodayBoard(station.inputs).activeNow.toClaim == 6)

        let eventID = "All-New Program@2026-12-02 15:00:00"
        await station.setClaimed(true, eventID: eventID)

        #expect(EventsBoard(station.inputs).toClaim.count == 5)
        #expect(EventsBoard(station.inputs).claimed.map(\.id) == [eventID])
        #expect(TodayBoard(station.inputs).activeNow.toClaim == 5)

        let reloaded = PublicStation(services: services)
        await reloaded.start()
        #expect(EventsBoard(reloaded.inputs).claimed.map(\.id) == [eventID])

        await reloaded.setClaimed(false, eventID: eventID)
        #expect(EventsBoard(reloaded.inputs).claimed.isEmpty)
        #expect(TodayBoard(reloaded.inputs).activeNow.toClaim == 6)
    }

    @Test func linkingFirstUIDHandsOffGuestPlanAndClaims() async throws {
        let services = try PublicFixture.services(for: .accountUID)
        let station = PublicStation(services: services)
        await station.start()
        #expect(station.inputs.uid == nil)

        let wallet = try #require(PullWallet(polychromes: 8_000, encryptedMasterTapes: 10))
        let lighter = try #require(PullTarget(agent: AgentID(1161), copy: .mindscape(0)))
        let eventID = "All-New Program@2026-12-02 15:00:00"

        await station.stepPity(on: .exclusive, by: 30)
        await station.setWallet(wallet)
        await station.addTarget(lighter)
        await station.setClaimed(true, eventID: eventID)

        let asiaUID = try #require(PublicUIDLookup.uid(from: "1300 0021 86"))
        await station.lookUpUID(asiaUID)
        await station.addLookedUpProxy()

        #expect(station.inputs.uid == asiaUID)
        let board = await PullsBoard(station.inputs)
        #expect(board.dials[0].pity == 30)
        #expect(board.wallet.now == 60)
        #expect(board.targets.map(\.target) == [lighter])
        #expect(station.inputs.archive.claims.claimedEventIDs(of: asiaUID) == [eventID])
    }
}
