import Foundation
import StationCore
import SwiftUI
import Synchronization
import Testing
@testable import StationPublicUI

struct StationHotPathTests {
    @Test func walletSaveRetriesArchiveOpenForThePersistedProfile() async throws {
        let services = try PublicFixture.services(for: .pulls)
        let folder = services.storeFolder
        let backup = folder.deletingLastPathComponent().appending(path: UUID().uuidString)
        try FileManager.default.moveItem(at: folder, to: backup)
        try Data().write(to: URL(filePath: folder.path, directoryHint: .notDirectory))
        let station = PublicStation(services: services)
        await station.openArchiveIfNeeded()
        #expect(station.store == nil && station.writeError != nil)
        let wallet = try #require(PullWallet(polychromes: 640, encryptedMasterTapes: 2))
        #expect(await station.setWallet(wallet) == false)
        try FileManager.default.removeItem(at: folder)
        try FileManager.default.moveItem(at: backup, to: folder)
        #expect(await station.setWallet(wallet))
        let persisted = try StationPublicStore(folder: folder)
        #expect(await persisted.archive.plans.planner(of: fixtureRole.uid).wallet == wallet)
        #expect(station.inputs.uid == fixtureRole.uid && station.writeError == nil)
    }

    @Test func openingResolvesLinkedAccountsOffTheMainThread() async throws {
        let base = try PublicFixture.services(for: .account)
        let storage = ThreadRecordingVault()
        let vault = PublicKeychainVault(storage: storage)
        try vault.save(#require(try base.vault.load(fixtureAccount)))
        let services = PublicServices(storeFolder: base.storeFolder, vault: vault, session: base.session,
                                      now: base.now, eventsFeed: base.eventsFeed, bannersAPI: base.bannersAPI,
                                      catalogURL: base.catalogURL, fallbackRegion: base.fallbackRegion,
                                      loadGate: base.loadGate, saveGate: base.saveGate, remoteArt: false)
        let station = PublicStation(services: services)

        async let first: Void = station.openArchiveIfNeeded()
        async let second: Void = station.openArchiveIfNeeded()
        _ = await (first, second)

        #expect(station.inputs.account == .hoyolab(fixtureRole, fixtureAccount))
        #expect(station.authenticatedUIDs == [fixtureRole.uid])
        #expect(storage.readThreads.withLock { $0 } == [false])
    }

    @Test func switchingProfilesReadsTheVaultOffTheMainThread() async throws {
        let base = try PublicFixture.services(for: .account)
        let storage = ThreadRecordingVault()
        let vault = PublicKeychainVault(storage: storage)
        try vault.save(#require(try base.vault.load(fixtureAccount)))
        let other = GameRole(uid: try #require(GameUID(rawValue: "1300002186")), region: .asia, nickname: "Alt", level: 1)
        let store = try StationPublicStore(folder: base.storeFolder)
        try await store.update { $0.profiles.upsert(other, linkedAccount: nil) }
        let services = PublicServices(storeFolder: base.storeFolder, vault: vault, session: base.session,
                                      now: base.now, eventsFeed: base.eventsFeed, bannersAPI: base.bannersAPI,
                                      catalogURL: nil, fallbackRegion: base.fallbackRegion,
                                      loadGate: base.loadGate, saveGate: base.saveGate, remoteArt: false)
        let station = PublicStation(services: services)
        await station.openArchiveIfNeeded()
        storage.readThreads.withLock { $0.removeAll() }
        await station.selectProfile(other.uid)
        #expect(station.inputs.account == .uidOnly(other))
        #expect(station.authenticatedUIDs == [fixtureRole.uid])
        #expect(!storage.readThreads.withLock { $0.contains(true) })
    }

    #if os(iOS)
    @Test func theVerifySheetDrawsWithoutReadingTheVault() async throws {
        let base = try PublicFixture.services(for: .todayVerify)
        let storage = ThreadRecordingVault()
        let vault = PublicKeychainVault(storage: storage)
        try vault.save(#require(try base.vault.load(fixtureAccount)))
        let services = PublicServices(storeFolder: base.storeFolder, vault: vault, session: base.session,
                                      now: base.now, eventsFeed: base.eventsFeed, bannersAPI: base.bannersAPI,
                                      catalogURL: nil, fallbackRegion: base.fallbackRegion,
                                      loadGate: base.loadGate, saveGate: base.saveGate, remoteArt: false,
                                      webPages: base.webPages)
        let station = PublicStation(services: services)
        await station.start()
        try #require(station.inputs.account.isLinked && !station.inputs.isOffline)
        storage.readThreads.withLock { $0.removeAll() }

        let window = makeHostedWindow(rootView: AccountVerifySheet().environment(station),
                                      size: CGSize(width: 402, height: 874))
        defer { window.isHidden = true }
        try await settleHosting(window)
        station.inputs.now = station.inputs.now.addingTimeInterval(60)
        try await settleHosting(window)

        #expect(!storage.readThreads.withLock { $0.contains(true) })
    }
    #endif

    @Test func repeatedBodyReadsWithTheSameBoardInputs() async throws {
        let station = try await openScene(.endgame)
        let clock = ContinuousClock()
        let expectedEndgame = EndgameBoard(station.inputs)
        let expectedEvents = EventsBoard(station.inputs)
        let reads: [() -> (EndgameBoard, EventsBoard)] = [
            { (EndgameBoard(station.inputs), EventsBoard(station.inputs)) },
            { (station.endgameBoard, station.eventsBoard) },
        ]
        var elapsed = [[Double](), [Double]()]
        for run in 0...7 {
            for (index, read) in reads.enumerated() {
                let start = clock.now
                var endgame = expectedEndgame
                var events = expectedEvents
                for _ in 0..<100 {
                    station.inputs.isReading.toggle()
                    (endgame, events) = read()
                }
                let milliseconds = start.duration(to: clock.now) / .milliseconds(1)
                #expect(endgame == expectedEndgame)
                #expect(events == expectedEvents)
                if run > 0 { elapsed[index].append(milliseconds) }
            }
        }
        #expect(station.endgameBoardMemo.buildCount == 1)
        #expect(station.eventsBoardMemo.buildCount == 1)
        print("100 Endgame and Events board reads before/after, ms: \(elapsed)")
    }

    @Test func eventsMemoTracksClaimsAndEndgameMemoTracksCycleClose() async throws {
        let station = try await openScene(.endgame)
        let event = try #require(station.eventsBoard.toClaim.first)
        let live = station.endgameBoard
        let close = try #require(live.resetsAt)

        await station.setClaimed(true, eventID: event.id)
        #expect(station.eventsBoard.claimed.contains { $0.id == event.id })
        #expect(station.eventsBoard == EventsBoard(station.inputs))
        #expect(station.eventsBoardMemo.buildCount == 2)
        #expect(station.endgameBoard == live)
        #expect(station.endgameBoardMemo.buildCount == 1)

        station.inputs.now = close
        #expect(station.endgameBoard != live)
        #expect(station.endgameBoard == EndgameBoard(station.inputs))
        #expect(station.endgameBoardMemo.buildCount == 2)
        #expect(station.eventsBoard == EventsBoard(station.inputs))
        #expect(station.eventsBoardMemo.buildCount == 3)
    }
}

nonisolated private final class ThreadRecordingVault: SecretStorage {
    let readThreads = Mutex<[Bool]>([])
    private let storage = MemorySecretStorage()

    func read(account: String) throws(HoYoLABVaultError) -> Data? {
        readThreads.withLock { $0.append(Thread.isMainThread) }
        return try storage.read(account: account)
    }

    func write(_ secret: Data, account: String) throws(HoYoLABVaultError) {
        try storage.write(secret, account: account)
    }

    func remove(account: String) throws(HoYoLABVaultError) {
        try storage.remove(account: account)
    }

    func accounts() throws(HoYoLABVaultError) -> [String] {
        try storage.accounts()
    }
}
