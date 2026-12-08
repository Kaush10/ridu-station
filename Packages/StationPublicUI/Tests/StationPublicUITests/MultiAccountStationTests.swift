import Foundation
import StationCore
import Synchronization
import Testing
@testable import StationPublicUI

struct MultiAccountStationTests {
    @Test func switchesThreeSessionsAndDisconnectsAnInactiveAccountWithoutLeakingReads() async throws {
        let base = try PublicFixture.services(for: .account)
        let second = GameRole(uid: GameUID(rawValue: "1300002186")!, region: .asia, nickname: "Second", level: 52)
        let third = GameRole(uid: GameUID(rawValue: "1500000077")!, region: .europe, nickname: "Third", level: 41)
        let secondID = HoYoLABAccountID(rawValue: "200000086")!
        let thirdID = HoYoLABAccountID(rawValue: "200000077")!
        let roles = [fixtureAccount: fixtureRole, secondID: second, thirdID: third]
        let fallback = PublicFixture.accountRouter(PublicFixtureScene.account.setup)
        let wrongRequest = Mutex(false)
        let holdSecond = Mutex(false)
        let secondWaiting = Mutex(false)
        let note = String(decoding: try #require(FixtureFiles.data("note.json")), as: UTF8.self)
        let session = PublicFixtureProtocol.session { [fixtureAccount] request in
            guard let url = request.url, url.host()?.hasSuffix(".hoyolab.com") == true else { return fallback(request) }
            let account = request.value(forHTTPHeaderField: "Cookie").flatMap(HoYoLABCookieJar.init(cookieHeader:))?.accountID
            guard let account, let role = roles[account] else {
                wrongRequest.withLock { $0 = true }
                return .status(401)
            }
            let path = url.path()
            if path.hasSuffix("/getUserGameRolesByCookie") {
                return Self.roleReply(role)
            }
            let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            if let requestedUID = query.first(where: { $0.name == "role_id" || $0.name == "uid" })?.value,
               requestedUID != role.uid.rawValue {
                wrongRequest.withLock { $0 = true }
                return .status(401)
            }
            if path.hasSuffix("/note"), account != fixtureAccount {
                if account == secondID, holdSecond.withLock({ $0 }) {
                    secondWaiting.withLock { $0 = true }
                    return .hold
                }
                let battery = account == secondID ? 74 : 119
                return .data(Data(note.replacingOccurrences(of: "\"current\":182", with: "\"current\":\(battery)").utf8))
            }
            if path.hasSuffix("/zzz/os/info") {
                return .file(account == secondID ? "checkin-info-signed.json" : "checkin-info.json")
            }
            return fallback(request)
        }
        defer { session.invalidateAndCancel() }

        let gates = Mutex<[HoYoLABAccountID: HoYoLABReadGate]>([:])
        let watch = FakeWatchTransport()
        let services = PublicServices(
            storeFolder: base.storeFolder, vault: base.vault, session: session, now: base.now, eventsFeed: base.eventsFeed,
            bannersAPI: base.bannersAPI, catalogURL: nil, fallbackRegion: base.fallbackRegion,
            loadGate: { account in gates.withLock { $0[account] ?? .open } },
            saveGate: { gate, account in gates.withLock { $0[account] = gate } },
            remoteArt: false, notifier: base.notifier, loadNotify: base.loadNotify, saveNotify: base.saveNotify,
            webPages: base.webPages, watchTransport: { watch })
        let station = PublicStation(services: services)
        await station.start()
        watch.report()
        let original = try #require(try base.vault.load(fixtureAccount))
        let firstPulls = station.inputs.archive.pulls.history(of: fixtureRole.uid).records
        #expect(firstPulls.count == 63)
        #expect(station.inputs.today?.battery.current == 182)
        #expect(station.inputs.checkIn?.signedToday == false)

        try await connect(secondID, role: second, to: station)
        #expect(station.inputs.account == .hoyolab(second, secondID))
        #expect(station.inputs.today?.battery.current == 74)
        #expect(station.inputs.checkIn?.signedToday == true)
        #expect(station.inputs.roster?.agents?.value.isEmpty == false)
        #expect(!station.inputs.archive.endgame.shiyuCycles(of: second.uid).isEmpty)
        #expect(station.inputs.archive.pulls.history(of: second.uid).isEmpty)

        try await connect(thirdID, role: third, to: station)
        #expect(station.inputs.today?.battery.current == 119)
        #expect(try base.vault.accounts() == [fixtureAccount, thirdID, secondID])
        #expect(try base.vault.load(fixtureAccount) == original)

        await station.selectProfile(second.uid)
        let paused = HoYoLABReadGate.paused(.sessionExpired(retcode: -100), since: station.now())
        station.setGate(paused)
        await station.selectProfile(fixtureRole.uid)
        #expect(station.inputs.gate == .open)
        await station.selectProfile(second.uid)
        #expect(station.inputs.gate == paused)
        let pausedWidget = try #require(PublicWidgetSnapshot.read(from: base.storeFolder))
        let pausedProxy = try #require(pausedWidget.selected)
        #expect(pausedWidget.readStatus(of: pausedProxy) == .estimate(lastRead: station.now()))
        station.setGate(.open)
        await station.selectProfile(third.uid)

        holdSecond.withLock { $0 = true }
        let switching = Task { await station.selectProfile(second.uid) }
        defer { switching.cancel() }
        try await waitUntil { secondWaiting.withLock { $0 } }
        let pendingWidget = try #require(PublicWidgetSnapshot.read(from: base.storeFolder))
        #expect(pendingWidget.selected?.id == second.uid)
        #expect(pendingWidget.selected?.battery?.current == 74)
        #expect(pendingWidget.checkIn == nil)
        #expect(watch.snapshots.last?.uid == second.uid)
        #expect(watch.snapshots.last?.dailies?.checkInSignedToday == nil)

        await station.selectProfile(fixtureRole.uid)
        await switching.value
        #expect(station.inputs.checkIn?.signedToday == false)
        #expect(station.inputs.today?.battery.current == 182)
        #expect(station.inputs.archive.pulls.history(of: fixtureRole.uid).records == firstPulls)
        #expect(watch.snapshots.last?.uid == fixtureRole.uid)
        #expect(watch.snapshots.last?.dailies?.checkInSignedToday == false)
        #expect(try await watch.deliver(.claimDailyCheckIn(uid: second.uid)) == .accountMismatch)

        #expect(await station.signOut(secondID))
        #expect(station.inputs.account == .hoyolab(fixtureRole, fixtureAccount))
        #expect(station.inputs.checkIn?.signedToday == false)
        #expect(try base.vault.accounts() == [fixtureAccount, thirdID])
        #expect(try base.vault.load(fixtureAccount) == original)
        #expect(station.inputs.archive.profiles[second.uid]?.linkedAccount == nil)
        #expect(station.inputs.archive.profiles[third.uid]?.linkedAccount == thirdID)

        await station.selectProfile(second.uid)
        let widget = try #require(PublicWidgetSnapshot.read(from: base.storeFolder))
        #expect(station.inputs.account == .uidOnly(second))
        #expect(station.inputs.today?.battery.current == 74)
        #expect(widget.selected?.id == second.uid)
        #expect(widget.selected?.linked == false)
        #expect(widget.checkIn == nil)
        let disk = WatchSnapshotStore(folder: base.storeFolder.appending(path: WatchSnapshotStore.folderName))
        #expect(disk.load()?.uid == second.uid)
        #expect(disk.load()?.dailies?.canClaimCheckIn == false)
        #expect(disk.load()?.dailies?.checkInSignedToday == nil)
        #expect(!wrongRequest.withLock { $0 })
    }

    @Test func migratesTheLegacyPauseToTheOriginalLoginOnly() throws {
        let suite = "RiduStation.MultiAccountTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let second = HoYoLABAccountID(rawValue: "200000086")!
        let since = america(12, 4, 9, 41)
        let paused = HoYoLABReadGate.paused(.sessionExpired(retcode: -100), since: since)
        defaults.set(try JSONEncoder().encode(paused), forKey: SavedReadGate.key)

        SavedReadGate.migrate(to: fixtureAccount, in: defaults)
        SavedReadGate.migrate(to: second, in: defaults)
        #expect(SavedReadGate.load(for: fixtureAccount, from: defaults) == paused)
        #expect(SavedReadGate.load(for: second, from: defaults) == .open)

        SavedReadGate.save(.retryLater(.rateLimited, at: since), for: second, to: defaults)
        #expect(SavedReadGate.load(for: fixtureAccount, from: defaults) == paused)
        #expect(SavedReadGate.load(for: second, from: defaults) == .retryLater(.rateLimited, at: since))
    }

    nonisolated private static func roleReply(_ role: GameRole) -> FixtureReply {
        .data(Data("""
            {"retcode":0,"data":{"list":[{"game_biz":"nap_global","region":"\(role.region.serverID)",
            "game_uid":"\(role.uid.rawValue)","nickname":"\(role.nickname)","level":\(role.level)}]}}
            """.utf8))
    }

    private func connect(_ id: HoYoLABAccountID, role: GameRole, to station: PublicStation,
                         sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let attempt = station.openSignIn()
        station.advanceSignIn(.pageLoaded(attempt))
        let header = "ltuid_v2=\(id.rawValue); ltoken_v2=fixture-\(id.rawValue)"
        try #require(station.checkSignIn(header, attempt: attempt))
        try await waitUntil(sourceLocation: sourceLocation) { station.signIn == .signedIn(role) }
        station.advanceSignIn(.youClose)
        try await waitUntil(sourceLocation: sourceLocation) { station.inputs.checkIn != nil && !station.inputs.isReading }
    }

    private func waitUntil(sourceLocation: SourceLocation = #_sourceLocation, _ predicate: () -> Bool) async throws {
        for _ in 0..<400 {
            if predicate() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(predicate(), sourceLocation: sourceLocation)
    }
}
