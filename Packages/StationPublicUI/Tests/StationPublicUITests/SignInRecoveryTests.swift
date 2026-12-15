import Foundation
import StationCore
import Synchronization
import Testing
@testable import StationPublicUI

struct SignInRecoveryTests {
    private let us = #"{"game_biz":"nap_global","region":"prod_gf_us","game_uid":"1000000042","nickname":"Proxy","level":60}"#
    private let duplicate = #"{"game_biz":"nap_global","region":"prod_gf_us","game_uid":"1000000042","nickname":"Older","level":59}"#
    private let asia = #"{"game_biz":"nap_global","region":"prod_gf_jp","game_uid":"1300002186","nickname":"Asia","level":38}"#
    private let otherGame = #"{"game_biz":"other","region":"prod_gf_jp","game_uid":"1300002186","nickname":"Other","level":38}"#
    private let mismatched = #"{"game_biz":"nap_global","region":"prod_gf_us","game_uid":"1300002186","nickname":"Wrong","level":38}"#
    private let captcha = FixtureReply.data(Data(#"{"retcode":1034}"#.utf8))
    private let challenge = PublicSignIn.failed(.roles(.captchaRequired(retcode: 1034)))

    @Test func oneDistinctEligibleProxyLinksAutomatically() async throws {
        let station = try await open([roles([otherGame, us, mismatched, duplicate])])
        _ = begin(station)
        try await until { station.signIn == .signedIn(fixtureRole) && station.inputs.today != nil && !station.inputs.isReading }
        #expect(station.inputs.account == .hoyolab(fixtureRole, fixtureAccount))
        #expect(station.inputs.archive.profiles.all.map(\.role) == [fixtureRole])
        #expect(station.uidLookup == .editing)
    }

    @Test func noEligibleProxyLeavesTheAccountAndManualLookupAlone() async throws {
        let station = try await open([roles([otherGame, mismatched])])
        let attempt = begin(station)
        try await until { station.signIn == .failed(.noZZZRole) }
        #expect(station.retrySignInRoleRead(attempt: attempt) == nil)
        #expect(try station.services.vault.accounts().isEmpty)
        #expect(station.inputs.account == .none)
        #expect(station.uidLookup == .editing)
    }

    @Test func multipleDistinctProxiesWaitForTheExplicitChoice() async throws {
        let station = try await open([roles([us, duplicate, asia])])
        let attempt = begin(station)
        let second = GameRole(uid: GameUID(rawValue: "1300002186")!, region: .asia, nickname: "Asia", level: 38)
        try await until { station.signIn == .choosing(attempt, PublicFixture.jar, roles: [fixtureRole, second]) }
        #expect(try station.services.vault.accounts().isEmpty)
        #expect(station.inputs.archive.profiles.all.isEmpty)
        // A late failure in the login page cannot discard results already returned by the role API.
        station.advanceSignIn(.pageFailed(attempt, offline: false))
        #expect(station.signIn == .choosing(attempt, PublicFixture.jar, roles: [fixtureRole, second]))
        station.advanceSignIn(.youChoose(second))
        try await until { station.signIn == .signedIn(second) && station.inputs.today != nil && !station.inputs.isReading }
        #expect(station.inputs.archive.profiles.selectedUID == second.uid)
        #expect(station.inputs.archive.profiles.all.count == 2)
    }

    @Test func onlyTheCurrentVerificationCanRefreshOrRetryAfterReload() async throws {
        let station = try await open([captcha, captcha, .failure(.notConnectedToInternet), roles([us])])
        let old = begin(station)
        try await until { station.signIn == challenge }
        #expect(station.signInVerifyPage() != nil)
        station.mergeSignInVerifyCookies("e_nap_token=fixture-old", attempt: old)
        let current = begin(station)
        try await until { station.signIn == challenge }
        station.mergeSignInVerifyCookies("e_nap_token=fixture-new", attempt: current)
        station.mergeSignInVerifyCookies("e_nap_token=fixture-stale", attempt: old)
        #expect(station.retrySignInAfterVerify(attempt: old) == nil)
        let verified = try #require(station.retrySignInAfterVerify(attempt: current))
        station.advanceSignIn(.pageFailed(current, offline: false))
        try await until { station.signIn == .failed(.roles(.offline)) }
        #expect(station.signInVerifyPage() == nil)
        #expect(try station.services.vault.accounts().isEmpty)
        #expect(station.retrySignInRoleRead(attempt: current) == nil)
        let retry = try #require(station.retrySignInRoleRead(attempt: verified))
        #expect(retry != verified)
        #expect(station.retrySignInRoleRead(attempt: verified) == nil)
        try await until { station.signIn == .signedIn(fixtureRole) && station.inputs.today != nil && !station.inputs.isReading }
        let saved = try station.services.vault.load(fixtureAccount)
        #expect(saved == PublicFixture.jar.merging(cookieHeader: "e_nap_token=fixture-new"))
    }

    @Test func closingOrExpiringTheSessionDiscardsThePendingVerification() async throws {
        let station = try await open([captcha, .data(Data(#"{"retcode":-100}"#.utf8))])
        let closed = begin(station)
        try await until { station.signIn == challenge }
        station.advanceSignIn(.youClose)
        #expect(station.signInVerifyPage() == nil)
        #expect(station.retrySignInAfterVerify(attempt: closed) == nil)
        #expect(station.pendingVerifyJar == nil)
        let expired = begin(station)
        try await until { station.signIn == .failed(.roles(.sessionExpired(retcode: -100))) }
        #expect(station.retrySignInRoleRead(attempt: expired) == nil)
        #expect(station.pendingVerifyJar == nil)
        #expect(try station.services.vault.accounts().isEmpty)
    }

    private func roles(_ rows: [String]) -> FixtureReply {
        .data(Data(#"{"retcode":0,"data":{"list":[\#(rows.joined(separator: ","))]}}"#.utf8))
    }

    private func begin(_ station: PublicStation) -> UUID {
        let attempt = station.openSignIn()
        station.advanceSignIn(.pageLoaded(attempt))
        station.signInCookies(PublicFixture.jar.headerValue, attempt: attempt)
        return attempt
    }

    private func open(_ replies: [FixtureReply]) async throws -> PublicStation {
        let base = try PublicFixture.services(for: .accountSignIn)
        let fixture = PublicFixture.accountRouter(PublicFixtureScene.accountSignIn.setup)
        let remaining = Mutex(replies)
        let session = PublicFixtureProtocol.session { request in
            guard request.url?.lastPathComponent == "getUserGameRolesByCookie" else { return fixture(request) }
            return remaining.withLock { $0.isEmpty ? .status(500) : $0.removeFirst() }
        }
        let services = PublicServices(
            storeFolder: base.storeFolder, vault: base.vault, session: session, now: base.now,
            eventsFeed: base.eventsFeed, bannersAPI: base.bannersAPI, catalogURL: nil, fallbackRegion: base.fallbackRegion,
            loadGate: base.loadGate, saveGate: base.saveGate, remoteArt: false, notifier: base.notifier,
            loadNotify: base.loadNotify, saveNotify: base.saveNotify, webPages: base.webPages,
            cloudKit: .noEntitlement, buildRequestPause: .zero)
        let station = PublicStation(services: services)
        await station.start()
        return station
    }

    private func until(_ predicate: () -> Bool) async throws {
        for _ in 0..<400 where !predicate() {
            try await Task.sleep(for: .milliseconds(5))
        }
        try #require(predicate())
    }
}
