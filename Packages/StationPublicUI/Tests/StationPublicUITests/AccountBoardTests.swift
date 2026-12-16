import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct AccountBoardTests {
    private func board(_ scene: PublicFixtureScene) async throws -> AccountBoard {
        let station = try await openScene(scene)
        return AccountBoard(station.inputs)
    }

    @Test func aLinkedProxyReadsLikePaper() async throws {
        let board = try await board(.account)

        #expect(!board.coldStart)
        #expect(board.header == AccountBoard.Header(nickname: "Proxy", title: "Inter-Knot Lv 60",
                                                    subtitle: "Inter-Knot Lv 60 · America",
                                                    maskedUID: "UID 1000····42",
                                                    uidLine: "UID 1000····42 · America",
                                                    monogram: "P", avatarURL: nil))
        #expect(board.wells.map(\.value) == ["345", "36", "14", "355"])
        #expect(board.wells.map(\.label) == ["Days", "Agents", "Bangboos", "Awards"])
        #expect(board.hoyolab == AccountBoard.Source(title: "HoYoLAB",
                                                     status: .init(lamp: .green, detail: "Signed in · read 9:41 AM"),
                                                     action: .refreshHoYoLAB, isEnabled: true))
        #expect(board.enka?.status == .init(lamp: .green, detail: "6 showcase builds · read 2 h ago"))
        #expect(board.enka?.isEnabled == true)
        #expect(board.proxies?.detail == "2 UIDs on this phone")
        #expect(board.proxies?.options.map(\.detail) == ["UID 1000····42 · America", "UID 1300····86 · Asia"])
        #expect(board.proxies?.options.map(\.title) == ["Proxy · 1000····42 · America", "Proxy · 1300····86 · Asia"])
        #expect(board.proxies?.options.map(\.subtitle) == ["UID 1000····42 · America · Lv 60", "UID 1300····86 · Asia · Lv 52"])
        #expect(board.connections.map(\.id) == [fixtureAccount])
        #expect(board.connections.map(\.countDetail) == ["HoYoLAB sign-in · 1 UID"])
        #expect(board.showcaseProxies.map(\.uid.rawValue) == ["1300002186"])
        #expect(board.totalUIDCount == 2)
    }

    @Test func multiAccountGroupsProxiesPerHoYoLABAccountAndShowcaseSeparately() async throws {
        let board = try await board(.accountMulti)

        #expect(board.header?.nickname == "kaushreverse")
        #expect(board.header?.subtitle == "Inter-Knot Lv 60 · America")
        #expect(board.header?.maskedUID == "UID 1000····82")
        #expect(board.totalUIDCount == 4)
        #expect(board.connections.count == 2)
        #expect(board.connections[0].title == "kaushreverse")
        #expect(board.connections[0].countDetail == "HoYoLAB sign-in · 2 UIDs")
        #expect(board.connections[0].proxies.map(\.nickname) == ["kaushreverse", "kaush_eu"])
        #expect(board.connections[0].proxies.map(\.isSelected) == [true, false])
        #expect(board.connections[1].title == "sixthstreet")
        #expect(board.connections[1].countDetail == "HoYoLAB sign-in · 1 UID")
        #expect(board.connections[1].proxies.map(\.nickname) == ["sixthstreet"])
        #expect(board.showcaseProxies.map(\.nickname) == ["Belle_main"])
        #expect(board.showcaseProxies.map(\.subtitle) == ["UID 1000····45 · America · Lv 58"])
    }

    @Test func anExpiredSessionKeepsTheLastReads() async throws {
        let board = try await board(.accountExpired)

        #expect(board.hoyolab?.status == .init(lamp: .amber, detail: "Session expired · read 6:29 AM"))
        #expect(board.hoyolab?.action == .signIn)
        #expect(board.wells.map(\.value) == ["345", "36", "14", "355"])
    }

    @Test func aPausedReadAsksForTheCheck() async throws {
        let board = try await board(.accountVerify)

        #expect(board.hoyolab?.status == .init(lamp: .amber, detail: "Verify in HoYoLAB · read 8:53 AM"))
        #expect(board.hoyolab?.action == .verify)
        #expect(board.hoyolab?.action?.isLit == true)
    }

    @Test func noProxyUsesTheWelcomeCardWithOrWithoutConnectivity() async throws {
        let cold = try await board(.accountColdStart)
        #expect(cold.coldStart && !cold.isOffline)
        #expect(cold.header == nil && cold.hoyolab == nil && cold.proxies == nil)

        let offline = try await board(.accountOffline)
        #expect(offline.coldStart && offline.isOffline)
    }

    @Test func failedRefreshKeepsTheProfileAndShowcaseVisible() async throws {
        let station = try await openScene(.account)
        var inputs = station.inputs
        let before = AccountBoard(inputs)
        inputs.gate = .retryLater(.offline, at: inputs.now.addingTimeInterval(60))
        inputs.agentReads.showcaseTriedAt = inputs.now
        inputs.agentReads.showcaseError = .offline

        let board = AccountBoard(inputs)
        #expect(board.hoyolab?.status == before.hoyolab?.status)
        #expect(board.hoyolab?.action == .reconnect)
        #expect(board.hoyolab?.isEnabled == true)
        #expect(board.enka?.status == before.enka?.status)
        #expect(board.enka?.isEnabled == false)
        #expect(board.wells == before.wells)
    }

    @Test func offlineDisablesOnlyTheKeysThatNeedTheNetwork() {
        var inputs = PublicInputs(now: america(12, 4, 9, 41), account: .hoyolab(fixtureRole, fixtureAccount))
        inputs.gate = .retryLater(.offline, at: america(12, 4, 9, 46))
        inputs.archive.profiles.upsert(fixtureRole, linkedAccount: fixtureAccount)

        let board = AccountBoard(inputs)
        #expect(board.isOffline)
        #expect(board.hoyolab == AccountBoard.Source(title: "HoYoLAB", status: .init(lamp: .green, detail: "Signed in"),
                                                     action: .reconnect, isEnabled: true))
        #expect(board.enka?.isEnabled == false)
        #expect(board.connections.map(\.id) == [fixtureAccount])
    }

    @Test func anElapsedRetryDeadlineEnablesRefresh() throws {
        var inputs = PublicInputs(now: america(12, 4, 9, 41), account: .hoyolab(fixtureRole, fixtureAccount))
        inputs.archive.profiles.upsert(fixtureRole, linkedAccount: fixtureAccount)
        inputs.gate = .retryLater(.httpError(500), at: inputs.now.addingTimeInterval(60))
        #expect(AccountBoard(inputs).hoyolab?.isEnabled == false)
        inputs.now.addTimeInterval(60)
        let source = try #require(AccountBoard(inputs).hoyolab)
        #expect(source.isEnabled && source.action == .refreshHoYoLAB)
        #expect(!source.status.detail.contains("trying again"))
    }

    @Test func oneUnavailableFeedDoesNotBlockSignIn() {
        var inputs = PublicInputs(now: america(12, 4, 9, 41))
        inputs.events = CatalogFeed(content: PublicEventsFeedClient.bundled, origin: .bundled(fallbackFrom: .offline))
        inputs.banners = CatalogFeed(content: [], origin: .live(fetchedAt: inputs.now))
        #expect(!AccountBoard(inputs).isOffline)
    }

    @Test func enkaProblemsReadPlainly() {
        var inputs = PublicInputs(now: america(12, 4, 9, 41), account: .uidOnly(fixtureRole))
        inputs.agentReads.showcaseTriedAt = america(12, 4, 9, 40)
        inputs.agentReads.showcaseError = .playerNotFound

        #expect(AccountBoard(inputs).enka?.status == .init(lamp: .amber, detail: "No showcase for this UID"))
        #expect(AccountBoard(inputs).hoyolab == AccountBoard.Source(title: "HoYoLAB", status: .init(lamp: .off,
                                                                    detail: "Not signed in"),
                                                                    action: .signIn, isEnabled: true))
        inputs.agentReads.showcaseError = .rateLimited
        #expect(AccountBoard(inputs).enka?.status.detail == "Enka is busy")
        inputs.agentReads.showcaseError = nil
        #expect(AccountBoard(inputs).enka?.status == .init(lamp: .off, detail: "Not read yet"))
    }

    @Test func chroniclePrivateExposesInstructionAndHoYoLABURL() {
        var inputs = PublicInputs(now: america(12, 4, 9, 41), account: .hoyolab(fixtureRole, fixtureAccount))
        inputs.gate = .paused(.chroniclePrivate(retcode: 10102), since: america(12, 4, 8, 53))
        let board = AccountBoard(inputs)
        #expect(board.isChroniclePrivate)
        #expect(board.hoyolab?.action == .retry)
        #expect(PublicWebPages.battleChronicleURL.absoluteString == "https://act.hoyolab.com/app/zzz-game-record/index.html")
    }

    @Test func anAccountPageOpensByLink() {
        #expect(PublicLink(path: "today?sheet=account&page=backup") == nil)
        #expect(PublicLink(path: "today?sheet=settings")?.showsSettings == true)
        #expect(PublicLink(path: "agents?sheet=account&page=signIn")?.sheet == .accountPage(.signIn))
        #expect(PublicLink(path: "today?sheet=account")?.sheet == .account)
        #expect(PublicLink(path: "today?sheet=account&page=nope") == nil)
        #expect(PublicLink(path: "today?sheet=account&page=uid")?.extras == [:])
        #expect(PublicSheetRoute.accountPage(.verify).isAccount)
        #expect(!PublicSheetRoute.codes.isAccount)
    }
}
