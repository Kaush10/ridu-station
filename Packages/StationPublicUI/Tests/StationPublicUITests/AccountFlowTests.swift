import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct AccountFlowTests {
    let jar = HoYoLABCookieJar(cookieHeader: "ltoken_v2=fixture-ltoken; ltuid_v2=200000042")!
    let asiaRole = GameRole(uid: GameUID(rawValue: "1300002186")!, region: .asia, nickname: "Proxy", level: 52)
    let first = UUID()
    let reload = UUID()

    private func reading(_ attempt: UUID) -> PublicSignIn {
        PublicSignIn.idle.on(.youOpen(attempt)).on(.pageLoaded(attempt)).on(.cookies(attempt, jar))
    }

    @Test func oneZZZRoleSavesWithoutAsking() {
        let flow = reading(first)
        #expect(flow == .reading(first, jar))

        let saving = flow.on(.rolesRead(first, [fixtureRole]))
        #expect(saving == .saving(first, jar, roles: [fixtureRole], chosen: fixtureRole))
        #expect(saving.on(.saved(first)) == .signedIn(fixtureRole))
    }

    @Test func severalRolesWaitForYourChoice() {
        let choosing = reading(first).on(.rolesRead(first, [fixtureRole, asiaRole]))
        #expect(choosing == .choosing(first, jar, roles: [fixtureRole, asiaRole]))
        #expect(!choosing.canReload && !choosing.canCheck)

        let stranger = GameRole(uid: GameUID(rawValue: "1500000001")!, region: .europe, nickname: "Other", level: 1)
        #expect(choosing.on(.youChoose(stranger)) == choosing)
        #expect(choosing.on(.youChoose(asiaRole)) == .saving(first, jar, roles: [fixtureRole, asiaRole], chosen: asiaRole))

        let cancelled = choosing.on(.youCancelChoosing)
        #expect(cancelled == .waiting(first))
        #expect(cancelled.canReload && cancelled.canCheck)
    }

    @Test func cookieGateWaitsForRedeemTokenOrChronicleDebounce() throws {
        var gate = PublicSignInCookieGate()
        gate.reset(attempt: first)

        let partial = try #require(HoYoLABCookieJar(cookieHeader: "ltoken_v2=tok; ltuid_v2=200000042"))
        let full = try #require(HoYoLABCookieJar(
            cookieHeader: "ltoken_v2=tok; ltuid_v2=200000042; cookie_token_v2=ct; account_mid_v2=mid"
        ))
        let chronicleURL = URL(string: "https://act.hoyolab.com/app/zzz-game-record/m.html")!

        #expect(gate.receive(partial.headerValue, attempt: first) == .wait)
        #expect(gate.navigated(to: chronicleURL, attempt: first) == .scheduleDebounce(first))
        #expect(gate.receive("cookie_token_v2=ct; account_mid_v2=mid", attempt: first) == .commit(first, full))
        #expect(gate.debounceFired(attempt: first) == .wait)

        gate.reset(attempt: reload)
        #expect(gate.receive(partial.headerValue, attempt: reload) == .wait)
        #expect(gate.navigated(to: chronicleURL, attempt: reload) == .scheduleDebounce(reload))
        #expect(gate.debounceFired(attempt: reload) == .commit(reload, partial))

        gate.reset(attempt: first)
        #expect(gate.receive(partial.headerValue, attempt: first) == .wait)
        #expect(gate.manualCheck(partial.headerValue, attempt: first) == .commit(first, partial))
    }

    @Test func theWebPageCanBeReloadedIfItDiesDuringRoleLookup() {
        let failed = reading(first).on(.pageFailed(first, offline: false))
        #expect(failed == .failed(.page))
        #expect(failed.canReload)
        #expect(failed.on(.rolesRead(first, [fixtureRole])) == .failed(.page))
        #expect(failed.on(.youOpen(reload)).on(.pageLoaded(reload)) == .waiting(reload))
    }

    @Test func partialCookiesWaitForNavigationToFinish() throws {
        let partial = try #require(HoYoLABCookieJar(cookieHeader: "ltoken_v2=tok; ltuid_v2=200000042"))
        let chronicle = URL(string: "https://act.hoyolab.com/app/zzz-game-record/m.html")!
        var gate = PublicSignInCookieGate()
        gate.reset(attempt: first)

        #expect(gate.receive(partial.headerValue, attempt: first) == .wait)
        #expect(gate.debounceFired(attempt: first) == .wait)
        #expect(gate.navigated(to: chronicle, attempt: first) == .scheduleDebounce(first))
        gate.navigationStarted(attempt: first)
        #expect(gate.debounceFired(attempt: first) == .wait)
        #expect(gate.navigated(to: chronicle, attempt: first) == .scheduleDebounce(first))
        #expect(gate.debounceFired(attempt: first) == .commit(first, partial))
    }

    @Test func answersForAPageYouReloadedNeverLand() {
        let reloaded = PublicSignIn.idle.on(.youOpen(first)).on(.youOpen(reload))
        #expect(reloaded == .loading(reload))
        #expect(reloaded.on(.cookies(first, jar)) == .loading(reload))
        #expect(reloaded.on(.pageFailed(first, offline: true)) == .loading(reload))

        let closed = reading(first).on(.youClose)
        #expect(closed == .idle)
        #expect(closed.on(.rolesRead(first, [fixtureRole])) == .idle)
    }

    @Test func checkingBeforeHoYoLABSignsYouInSaysSoAndKeepsWatching() {
        let loading = PublicSignIn.idle.on(.youOpen(first))
        #expect(!loading.canCheck)
        let waiting = loading.on(.pageLoaded(first))
        #expect(waiting.canCheck)

        let notYet = waiting.on(.noSession(first))
        #expect(notYet == .notSignedIn(first))
        #expect(notYet.canCheck)
        #expect(notYet.canReload)
        #expect(waiting.on(.noSession(reload)) == waiting)
        #expect(notYet.on(.cookies(reload, jar)) == notYet)
        #expect(notYet.on(.cookies(first, jar)) == .reading(first, jar))
        #expect(notYet.on(.pageFailed(first, offline: true)) == .failed(.offline))
        #expect(notYet.on(.youOpen(reload)) == .loading(reload))
        #expect(notYet.on(.youClose) == .idle)
        #expect(!reading(first).canCheck)

        #expect(waiting.on(.accountOnly(first)) == .failed(.accountOnly))
        #expect(notYet.on(.accountOnly(first)) == .failed(.accountOnly))
        #expect(notYet.on(.accountOnly(reload)) == notYet)
    }

    @Test func theSheetHoldsWhileASaveLands() {
        let saving = reading(first).on(.rolesRead(first, [fixtureRole]))
        #expect(saving.isSaving)
        #expect(!saving.canReload)
        #expect(saving.on(.youClose) == saving)
        #expect(saving.on(.youOpen(reload)) == saving)
        #expect(saving.on(.saved(reload)) == saving)
        #expect(saving.on(.saveFailed(first, .keychain)) == .failed(.keychain))
    }

    @Test func failuresSettleAndATapStartsOver() {
        let loading = PublicSignIn.idle.on(.youOpen(first))
        #expect(loading.on(.pageFailed(first, offline: true)) == .failed(.offline))
        #expect(loading.on(.pageLoaded(first)).on(.pageFailed(first, offline: false)) == .failed(.page))
        #expect(reading(first).on(.rolesRead(first, [])) == .failed(.noZZZRole))
        #expect(reading(first).on(.rolesFailed(first, .captchaRequired(retcode: 1034))) == .failed(.roles(.captchaRequired(retcode: 1034))))

        let failed = PublicSignIn.failed(.offline)
        #expect(failed.canReload)
        #expect(failed.on(.youOpen(reload)) == .loading(reload))
        #expect(failed.on(.youClose) == .idle)
    }

    @Test func aUIDNeedsAServerPrefix() {
        #expect(PublicUIDLookup.uid(from: " 1300 0021 86 ") == GameUID(rawValue: "1300002186"))
        #expect(PublicUIDLookup.uid(from: "1200000042") == nil)
        #expect(PublicUIDLookup.uid(from: "10000042") == nil)
        #expect(PublicUIDLookup.uid(from: "13000042") == nil)
        #expect(PublicUIDLookup.uid(from: "13000") == nil)
        #expect(PublicUIDLookup.uid(from: "13000O2186") == nil)
        #expect(PublicUIDLookup.errorMessage(for: "10000042") == "Global servers only (America, Europe, Asia, TW/HK/MO)")
        #expect(PublicUIDLookup.errorMessage(for: "1900000042") == "Global servers only (America, Europe, Asia, TW/HK/MO)")
        #expect(PublicUIDLookup.errorMessage(for: "1000000042") == nil)
    }

    @Test func aLookupForAUIDYouEditedAwayNeverLands() throws {
        let uid = try #require(GameUID(rawValue: "1000000042"))
        let other = try #require(GameUID(rawValue: "1300002186"))
        let showcase = try fixtureShowcase(uid)

        let looking = PublicUIDLookup.editing.on(.youLookUp(uid))
        #expect(looking.on(.youEdit).on(.answered(uid, .success(showcase))) == .editing)
        #expect(looking.on(.answered(other, .failure(.playerNotFound))) == looking)
        #expect(looking.on(.answered(uid, .failure(.playerNotFound))) == .failed(uid, .playerNotFound))

        let found = looking.on(.answered(uid, .success(showcase)))
        #expect(found == .found(showcase))
        #expect(showcase.role == fixtureRole)
        #expect(found.on(.added(asiaRole)) == found)
        #expect(found.on(.added(fixtureRole)) == .added(fixtureRole))
        #expect(PublicUIDLookup.added(fixtureRole).on(.youEdit) == .added(fixtureRole))
    }
}

func fixtureShowcase(_ uid: GameUID, at fetchedAt: Date = america(12, 4, 7, 41)) throws -> EnkaShowcase {
    let data = try #require(FixtureFiles.data("agents-enka.json"))
    return try EnkaShowcase(response: data, uid: uid, calculator: StatCalculator(tables: .bundled), fetchedAt: fetchedAt)
}
