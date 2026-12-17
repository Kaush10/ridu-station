#if DEBUG
import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct CeremonyLabPreviewTests {
    @Test func pickerReachesEveryAccountStateAndHidesIconsWithoutAPack() {
        let bare = CeremonyLabRoute.groups(hasIcons: false).flatMap(\.routes)
        let full = CeremonyLabRoute.groups(hasIcons: true).flatMap(\.routes)

        #expect(CeremonyLabAccountState.allCases.allSatisfy { bare.contains(.account($0)) })
        #if RIDU_PAID_PASS
        #expect(!bare.contains(.icon(.buy)))
        #expect(full.contains(.icon(.inspector)))
        #else
        #expect(bare == full)
        #endif
        #expect(Set(full).count == full.count)
    }

    @Test func choosingASampleProxyFinishesInsideTheTemporaryStation() async throws {
        let host = CeremonyLabAccountHost(.chooseProxy)
        let station = host.station
        signIn(host, as: .chooseProxy)

        try await until { if case .choosing = station.signIn { true } else { false } }
        guard case .choosing(_, _, let roles) = station.signIn else { return }
        #expect(roles.map(\.nickname) == ["Proxy", "Wise", "Belle"])

        station.advanceSignIn(.youChoose(roles[1]))
        try await until { station.signIn == .signedIn(roles[1]) }
        #expect(station.inputs.uid?.rawValue == "1500000042")
        #expect(station.services.storeFolder.path.hasPrefix(URL.temporaryDirectory.path))
    }

    @Test func solvingTheQuickCheckLeadsToTheProxyPicker() async throws {
        let host = CeremonyLabAccountHost(.captcha)
        let station = host.station
        signIn(host, as: .captcha)

        try await until { station.signIn == .failed(.roles(.captchaRequired(retcode: 1034))) }
        #expect(station.signInVerifyPage()?.host == "ceremony-lab.invalid")
        station.retrySignInAfterVerify()
        try await until { if case .choosing = station.signIn { true } else { false } }
    }

    @Test(arguments: [
        (CeremonyLabAccountState.offline, PublicSignIn.Failure.offline), (.pageFailed, .page),
        (.missingRecords, .accountOnly), (.noZenlessAccount, .noZZZRole), (.saveFailed, .keychain),
    ])
    func signInFailuresOpenOnTheirOwnCard(state: CeremonyLabAccountState, failure: PublicSignIn.Failure) async throws {
        let host = CeremonyLabAccountHost(state)
        signIn(host, as: state)

        try await until { host.station.signIn == .failed(failure) }
    }

    @Test(arguments: [CeremonyLabAccountState.verifyAccount, .privateChronicle])
    func verificationOpensPausedOnALocalPage(state: CeremonyLabAccountState) async throws {
        let host = CeremonyLabAccountHost(state)
        await host.prepare()

        guard case .paused(let error, _) = host.station.inputs.gate else {
            Issue.record("Expected a paused account")
            return
        }
        #expect(error == state.pause)
        #expect(host.station.verifyPage()?.host == "ceremony-lab.invalid")
    }

    @Test func showcaseLookupFindsASampleProxy() async throws {
        let host = CeremonyLabAccountHost(.showcaseUID)
        await host.station.lookUpUID(try #require(GameUID(rawValue: "1000000042")))

        guard case .found(let showcase) = host.station.uidLookup else {
            Issue.record("Expected the sample showcase")
            return
        }
        #expect(showcase.player.nickname == "Sample Proxy")
    }

    #if RIDU_PAID_PASS && os(iOS)
    @Test func scriptedPurchaseUnlocksAndChangesOnlyTheSampleIcon() async {
        let store = StationIconStore(ceremonyLab: CeremonyLabIconState.buy.script)
        #expect(store.unlockedPacks.isEmpty)

        await store.purchase(.collection(.icons))
        #expect(store.unlockedPacks == Set(StationIconPack.allCases))
        #expect(StationIconStore.shared.unlockedPacks.isEmpty)

        let installed = StationIconStore.shared.installedIcon
        await store.install(StationIcon(id: "Station04", name: "Alley Cat", light: 0, dark: 0))
        #expect(store.installedIcon == "Station04")
        #expect(StationIconStore.shared.installedIcon == installed)
    }

    @Test func scriptedStatesOpenLikeTheirStoreKitCounterparts() async {
        #expect(StationIconStore(ceremonyLab: CeremonyLabIconState.refunded.script).refunded)
        #expect(StationIconStore(ceremonyLab: CeremonyLabIconState.change.script).supporter)
        #expect(!StationIconStore(ceremonyLab: CeremonyLabIconState.purchasesOff.script).canMakePayments)

        let nothing = StationIconStore(ceremonyLab: CeremonyLabIconState.nothingToRestore.script)
        await nothing.restore()
        #expect(nothing.status == .nothingToRestore)
        #expect(nothing.unlockedPacks.isEmpty)
    }
    #endif

    private func signIn(_ host: CeremonyLabAccountHost, as state: CeremonyLabAccountState) {
        let attempt = host.station.openSignIn()
        host.station.advanceSignIn(.pageLoaded(attempt))
        state.play(on: host.station, attempt: attempt)
    }

    private func until(_ predicate: () -> Bool) async throws {
        for _ in 0..<500 where !predicate() {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(predicate())
    }
}
#endif
