import Foundation
import StationCore
import Synchronization
import Testing
@testable import StationPublicUI

struct PublicFixtureTests {
    @Test func everySceneOpensOnItsClock() async throws {
        for scene in PublicFixtureScene.allCases {
            let station = try await openScene(scene)
            let online = scene != .accountOffline && scene != .codexOffline
            #expect(station.inputs.now == scene.now, "\(scene)")
            #expect(station.inputs.events.map { if case .live = $0.origin { true } else { false } } == online, "\(scene)")
            #expect(station.inputs.catalogCheckedAt == (online ? scene.now : nil), "\(scene)")
            #expect(station.inputs.isOffline == !online, "\(scene)")
            #expect(station.writeError == nil, "\(scene)")
        }
    }

    @Test func offlineLaunchUsesTheVerifiedCatalogAndItsOriginalFetchTime() async throws {
        let base = try PublicFixture.services(for: .accountOffline)
        let file = base.storeFolder.appending(path: "catalog-cache.plist")
        let url = try #require(base.catalogURL)
        let wire = Data(#"""
        {"schemaVersion":1,"generatedAt":"2030-01-01T00:00:00Z","patchVersion":"9.0",
         "agents":[{"id":1011,"name":"Anby","fullName":"Anby Demara","rarity":"A","specialty":"Stun",
                    "attribute":"Electric","portrait":"https://example.test/anby.png","circleIcon":"https://example.test/icon.png"}],
         "wEngines":[],"bangboos":[],"discSets":[],"coming":[],"codes":[]}
        """#.utf8)
        let earlier = base.now().addingTimeInterval(-3600)
        let store = PublicCatalogStore(cacheURL: file, now: { earlier })
        try await store.refresh(session: PublicFixtureProtocol.session { _ in .data(wire) }, from: url)
        let services = PublicServices(storeFolder: base.storeFolder, vault: base.vault, session: base.session,
                                      now: base.now, eventsFeed: base.eventsFeed, bannersAPI: base.bannersAPI,
                                      catalogURL: url, fallbackRegion: base.fallbackRegion,
                                      loadGate: { _ in .open }, saveGate: { _, _ in }, remoteArt: false, catalogCacheURL: file)
        let station = PublicStation(services: services)
        await station.start()
        #expect(station.inputs.catalog.patchVersion == "9.0")
        #expect(station.inputs.catalogCheckedAt == earlier)
    }

    @Test func aFixtureSessionRefusesAnythingItDoesNotServe() async throws {
        let services = try PublicFixture.services(for: .today)
        for address in ["https://example.com/", "https://sg-public-api.hoyolab.com/event/nap_ledger/month_info"] {
            await #expect(throws: URLError.self) {
                _ = try await services.session.data(from: URL(string: address)!)
            }
        }
        #expect(services.catalogURL?.host() == "catalog.stationpublic.invalid")
    }

    @Test func aNewerBuildsArchiveIsNeverOverwritten() async throws {
        let services = try PublicFixture.services(for: .today)
        let file = services.storeFolder.appending(path: "archive.json")
        let newer = Data(#"{"schemaVersion":2}"#.utf8)
        try newer.write(to: file)

        let station = PublicStation(services: services)
        await station.start()
        await station.setClaimed(true, eventID: "potential-hypothesis")

        #expect(station.writeError == .newerSchema(found: 2, supported: 1))
        #expect(station.inputs.archive == PublicArchive())
        #expect(try Data(contentsOf: file) == newer)
    }

    @Test func aCappedReadKeepsWhenTheBatteryFilled() {
        let earlier = PublicFixture.snapshot(at: america(12, 4, 8, 35), battery: 237, fullAt: america(12, 4, 8, 53),
                                             engagement: 400)
        let capped = PublicFixture.snapshot(at: america(12, 4, 9, 41), battery: 240, fullAt: america(12, 4, 9, 41),
                                            engagement: 400)
        let charging = PublicFixture.snapshot(at: america(12, 4, 9, 41), battery: 200, fullAt: america(12, 4, 13, 41),
                                              engagement: 400)

        #expect(PublicStation.keepingCapTime(capped, previous: earlier).battery.fullAt == america(12, 4, 8, 53))
        #expect(PublicStation.keepingCapTime(capped, previous: nil).battery.fullAt == america(12, 4, 9, 41))
        #expect(PublicStation.keepingCapTime(charging, previous: earlier) == charging)
    }

    @Test func comingBackReadsHoYoLABAgainOnlyOnceTheLastReadIsStale() async throws {
        let base = try PublicFixture.services(for: .today)
        let clock = Mutex(PublicFixtureScene.today.now)
        let noteReads = Mutex(0)
        let route = PublicFixture.router(PublicFixtureScene.today.setup.files)
        let services = PublicServices(
            storeFolder: base.storeFolder, vault: base.vault,
            session: PublicFixtureProtocol.session { request in
                if request.url?.path().hasSuffix("/note") == true { noteReads.withLock { $0 += 1 } }
                return route(request)
            },
            now: { clock.withLock { $0 } }, eventsFeed: base.eventsFeed, bannersAPI: base.bannersAPI,
            catalogURL: base.catalogURL, fallbackRegion: base.fallbackRegion, loadGate: { _ in .open }, saveGate: { _, _ in })
        let station = PublicStation(services: services)
        await station.start()
        #expect(noteReads.withLock { $0 } == 1)

        clock.withLock { $0 = america(12, 4, 9, 55) }
        await station.resumed()
        #expect(noteReads.withLock { $0 } == 1)
        #expect(station.inputs.now == america(12, 4, 9, 55))

        clock.withLock { $0 = america(12, 4, 9, 56) }
        await station.resumed()
        #expect(noteReads.withLock { $0 } == 2)
    }
}
