import Foundation
import StationCore
import Synchronization
import Testing
@testable import StationPublicUI

struct RefreshTimingTests {
    private final class Probe: Sendable {
        nonisolated let time: Mutex<Date>

        init() { time = Mutex(america(12, 5, 3, 59)) }
        nonisolated let notes = Mutex(0)
        nonisolated let statuses = Mutex(0)

        func start(crossDuringStatus: Bool = false) async throws -> PublicStation {
            let base = try PublicFixture.services(for: .today)
            let route = PublicFixture.router(PublicFixtureScene.today.setup.files)
            let session = PublicFixtureProtocol.session { [self] request in
                let path = request.url?.path() ?? ""
                if path.hasSuffix("/note") { notes.withLock { $0 += 1 } }
                if path.hasSuffix("/zzz/os/info") {
                    let count = statuses.withLock { $0 += 1; return $0 }
                    if crossDuringStatus, count == 1 {
                        time.withLock { $0.addTimeInterval(60) }
                        return .file("checkin-info-signed.json")
                    }
                }
                return route(request)
            }
            let services = PublicServices(
                storeFolder: base.storeFolder, vault: base.vault, session: session,
                now: { [self] in time.withLock { $0 } }, eventsFeed: base.eventsFeed, bannersAPI: base.bannersAPI,
                catalogURL: base.catalogURL, fallbackRegion: base.fallbackRegion, loadGate: { _ in .open }, saveGate: { _, _ in })
            let station = PublicStation(services: services)
            await station.start()
            return station
        }
    }

    @Test(arguments: ["resume", "background", "foreground"])
    func resetOverridesRecentRead(_ path: String) async throws {
        let probe = Probe()
        let station = try await probe.start()
        #expect(probe.notes.withLock { $0 } == 1)
        probe.time.withLock { $0.addTimeInterval(60) }
        switch path {
        case "background": await station.backgroundRefresh()
        case "foreground": await station.foregroundMinute()
        default: await station.resumed()
        }
        #expect(station.inputs.checkIn != nil)
        #expect(probe.notes.withLock { $0 } == 2)
        await station.resumed()
        #expect(probe.notes.withLock { $0 } == 2)
    }

    @Test func delayedStatusIsNotFiledUnderTomorrow() async throws {
        let probe = Probe()
        let station = try await probe.start(crossDuringStatus: true)
        #expect(probe.statuses.withLock { $0 } == 2)
        #expect(station.inputs.checkIn?.signedToday == false)
        #expect(station.inputs.now == america(12, 5, 4, 0))
    }

    @Test func retryDeadlineWinsOverFreshnessAndPausedStaysPaused() async throws {
        let probe = Probe()
        probe.time.withLock { $0.addTimeInterval(3600) }
        let station = try await probe.start()
        station.setGate(.open.on(.readFailed(.offline, at: station.inputs.now)))
        probe.time.withLock { $0.addTimeInterval(299) }
        await station.resumed()
        #expect(probe.notes.withLock { $0 } == 1)
        probe.time.withLock { $0.addTimeInterval(1) }
        await station.resumed()
        #expect(probe.notes.withLock { $0 } == 2)
        station.setGate(.paused(.chroniclePrivate(retcode: 10102), since: station.inputs.now))
        probe.time.withLock { $0.addTimeInterval(1200) }
        await station.resumed()
        #expect(probe.notes.withLock { $0 } == 2)
    }

    @Test(arguments: [HoYoLABError.offline, .httpError(500)])
    func foregroundRetriesOnceWhenTheDeadlinePasses(_ error: HoYoLABError) async throws {
        let probe = Probe()
        probe.time.withLock { $0.addTimeInterval(3600) }
        let station = try await probe.start()
        station.setGate(.retryLater(error, at: station.inputs.now.addingTimeInterval(120)))
        probe.time.withLock { $0.addTimeInterval(60) }
        await station.foregroundMinute()
        #expect(probe.notes.withLock { $0 } == 1)
        probe.time.withLock { $0.addTimeInterval(60) }
        await station.foregroundMinute()
        #expect(station.inputs.gate == .open)
        #expect(probe.notes.withLock { $0 } == 2)
        probe.time.withLock { $0.addTimeInterval(1200) }
        await station.foregroundMinute()
        station.setGate(.paused(.chroniclePrivate(retcode: 10102), since: station.inputs.now))
        await station.foregroundMinute()
        #expect(probe.notes.withLock { $0 } == 2)
    }

    @Test func freshBackgroundReadIsReusedWhenTheFeedsAreDue() async throws {
        let probe = Probe()
        let station = try await probe.start()
        probe.time.withLock { $0.addTimeInterval(901) }
        await station.backgroundRefresh()
        await station.resumed()
        #expect(probe.notes.withLock { $0 } == 2)
    }
}
