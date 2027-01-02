import Foundation
import StationCore
import Testing
@testable import StationPublicUI

struct WidgetFactsTests {
    @Test func theMorningsFeedCheckInAndReadReachTheWidgetSnapshot() async throws {
        let station = try await openScene(.today)
        await station.publishWidgetFacts()

        let snapshot = try #require(PublicWidgetSnapshot.read(from: station.services.storeFolder))
        #expect(station.widgetSnapshot == snapshot)
        let proxy = try #require(snapshot.selected)
        #expect(snapshot.checkedIn(proxy, at: america(12, 4, 9, 41)) == false)
        #expect(snapshot.readStatus(of: proxy) == .live(readAt: america(12, 4, 9, 41)))
        #expect(proxy.battery?.current == 182)
        #expect(snapshot.activeDoubleDrop(at: america(12, 4, 9, 41), on: .america)?.kind == .areaPatrol)
        #expect(proxy.endgame?.assault?.stars == 6)
        #expect(station.writeError == nil)
    }

    @Test func aPausedSessionMarksEveryLinkedProxyAsAnEstimate() async throws {
        let station = try await openScene(.widgetsPaused)
        await station.publishWidgetFacts()

        let snapshot = try #require(PublicWidgetSnapshot.read(from: station.services.storeFolder))
        let proxy = try #require(snapshot.selected)
        #expect(snapshot.readsPausedSince == america(12, 4, 9, 41))
        #expect(snapshot.readStatus(of: proxy) == .estimate(lastRead: america(12, 4, 9, 41)))
        #expect(proxy.battery?.estimated(at: america(12, 4, 12, 53)).current == 214)
    }

    @Test func guestPublishesTheCatalogAssaultWindowWhenTheWikiHasNoRotation() async throws {
        let station = try await openScene(.endgameUnlinked)
        station.inputs.companion.currentAssaultBrief = nil
        station.inputs.companion.recentAssaultBriefs = []
        await station.publishWidgetFacts()

        let snapshot = try #require(PublicWidgetSnapshot.read(from: station.services.storeFolder))
        #expect(snapshot.assaultWindow == .init(opens: america(11, 21, 4, 0), closes: america(12, 5, 4, 0)))
        let board = EndgameBoard(station.inputs)
        guard case .unlinked(_, _, let bosses) = board.assault else {
            Issue.record("Expected the catalog's guest lineup")
            return
        }
        #expect(bosses.map(\.name) == ["Corrupted Overlord Pompey", "Dead End Butcher", "Typhon Destroyer"])
    }

    @Test func factsChangeWhenTheGameDayTurns() async throws {
        let station = try await openScene(.todayCalm)
        let morning = station.widgetFacts
        #expect(morning.checkIn?.signed == true)

        station.inputs.now = america(12, 5, 4, 0)
        station.inputs.checkIn = nil
        #expect(station.widgetFacts.checkIn == nil)
        #expect(station.widgetFacts.doubleDrops == morning.doubleDrops)
    }

    @Test @MainActor func externalSecondaryGateUpdatesReflectAfterRefreshAndResume() async throws {
        let suiteName = "StationPublicUI.GateCacheTest.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let baseServices = try PublicFixture.services(for: .today)
        let secondAccount = try #require(HoYoLABAccountID(rawValue: "88888888"))
        let secondUID = try #require(GameUID(rawValue: "1000000002"))
        let secondRole = GameRole(uid: secondUID, region: .america, nickname: "AltProxy", level: 55)
        let secondJar = try #require(HoYoLABCookieJar(cookieHeader: "ltuid_v2=88888888; ltoken_v2=second-token; cookie_token_v2=second-cookie"))

        nonisolated final class DefaultsBox: @unchecked Sendable {
            let defaults: UserDefaults
            init(_ defaults: UserDefaults) { self.defaults = defaults }
        }
        let box = DefaultsBox(defaults)
        let services = PublicServices(
            storeFolder: baseServices.storeFolder,
            vault: baseServices.vault,
            session: baseServices.session,
            now: baseServices.now,
            eventsFeed: baseServices.eventsFeed,
            bannersAPI: baseServices.bannersAPI,
            catalogURL: baseServices.catalogURL,
            fallbackRegion: baseServices.fallbackRegion,
            loadGate: { SavedReadGate.load(for: $0, from: box.defaults) },
            saveGate: { SavedReadGate.save($0, for: $1, to: box.defaults) },
            migrateGate: { SavedReadGate.migrate(to: $0, in: box.defaults) },
            remoteArt: false
        )
        let station = PublicStation(services: services)
        await station.openArchiveIfNeeded()
        let saved = await station.write { archive in
            archive.profiles.upsert(secondRole, linkedAccount: secondAccount)
        }
        #expect(saved)
        try baseServices.vault.save(secondJar)
        station.resolveAccount(force: true)
        #expect(station.authenticatedUIDs.contains(secondUID))

        func expectedFacts(pausedUIDs: [GameUID]?) -> PublicWidgetFacts {
            let checkIn = station.inputs.checkIn.flatMap { checkIn in
                station.inputs.uid.map { uid in
                    PublicWidgetSnapshot.CheckInDay(uid: uid, gameDay: station.inputs.clock.day(containing: station.inputs.now),
                                                    signed: checkIn.signedToday)
                }
            }
            let assaultWindow = station.inputs.activeAssaultBrief.map {
                CatalogEndgame.Window(opens: $0.startsAt, closes: $0.endsAt)
            } ?? station.inputs.activeAssaultLineup.map {
                CatalogEndgame.Window(opens: $0.opens, closes: $0.closes)
            }
            return PublicWidgetFacts(
                feed: station.inputs.events?.content.events, checkIn: checkIn, gate: station.inputs.gate,
                authenticatedUIDs: station.authenticatedUIDs, assaultWindow: assaultWindow,
                pausedUIDs: pausedUIDs
            )
        }

        let initialFacts = station.widgetFacts
        #expect(station.gate(for: secondAccount) == .open)
        #expect(initialFacts == expectedFacts(pausedUIDs: nil))

        let pausedGate = HoYoLABReadGate.paused(.sessionExpired(retcode: -100), since: baseServices.now())
        SavedReadGate.save(pausedGate, for: secondAccount, to: defaults)
        await station.refresh()
        #expect(station.gate(for: secondAccount) == pausedGate)
        #expect(station.widgetFacts == expectedFacts(pausedUIDs: [secondUID]))

        SavedReadGate.save(.open, for: secondAccount, to: defaults)
        await station.resumed()
        #expect(station.gate(for: secondAccount) == .open)
        #expect(station.widgetFacts == expectedFacts(pausedUIDs: nil))
    }
}
