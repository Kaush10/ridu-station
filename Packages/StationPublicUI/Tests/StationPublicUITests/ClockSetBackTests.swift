import Foundation
import StationCore
import Synchronization
import Testing
@testable import StationPublicUI

/// The phone's clock ran ahead while the station read the account, then was set right. What the fast clock stamped is
/// dated after every read that follows, and mustn't stand in for them until its day comes.
struct ClockSetBackTests {
    nonisolated private static let threeDays: TimeInterval = 3 * 86_400
    private let yixuan = AgentID(1371)
    private let anby = AgentID(1011)

    /// What the account says once the clock is right, by fixture reply.
    nonisolated private static let changes = [
        "note.json": (#""current":182"#, #""current":60"#),
        "index.json": (#""active_days":345"#, #""active_days":346"#),
        "agents-avatar-basic.json": (#""id":1011,"level":20"#, #""id":1011,"level":30"#),
        "agents-avatar-info.json": (#""id":1011,"level":20"#, #""id":1011,"level":30"#),
        "agents-buddy-info.json": (#""name":"Butler","rarity":"S","level":50"#,
                                   #""name":"Butler","rarity":"S","level":60"#),
        "hadal-info-v2.json": (#""score":21300"#, #""score":24000"#),
        "hadal-mem-detail-v2.json": (#""total_score":14920"#, #""total_score":16000"#),
        "agents-enka.json": (#""Nickname": "Proxy""#, #""Nickname": "Renamed""#),
    ]

    nonisolated private final class Phone: Sendable {
        let rightTime: Date
        private let state: Mutex<(now: Date, isRight: Bool, feedReads: Int)>

        init(rightTime: Date, ahead: TimeInterval) {
            self.rightTime = rightTime
            state = Mutex((rightTime.addingTimeInterval(ahead), false, 0))
        }

        var now: Date { state.withLock { $0.now } }
        var feedReads: Int { state.withLock { $0.feedReads } }

        func setClockRight() {
            state.withLock { $0 = (rightTime, true, $0.feedReads) }
        }

        func answer(_ request: URLRequest, as reply: FixtureReply?) -> FixtureReply? {
            let isRight = state.withLock { state in
                if request.url?.host() == "starrailassistant.top" { state.feedReads += 1 }
                return state.isRight
            }
            guard isRight, case .file(let name) = reply, let (old, new) = ClockSetBackTests.changes[name],
                  let body = FixtureFiles.data(name) else { return reply }
            return .data(Data(String(decoding: body, as: UTF8.self).replacingOccurrences(of: old, with: new).utf8))
        }
    }

    private func services(for scene: PublicFixtureScene, setup: PublicFixture.Setup? = nil, ahead: TimeInterval,
                          gate: HoYoLABReadGate = .open) throws -> (PublicServices, Phone) {
        let base = try PublicFixture.services(for: scene)
        let phone = Phone(rightTime: base.now(), ahead: ahead)
        let fixture = PublicFixture.accountRouter(setup ?? scene.setup)
        let session = PublicFixtureProtocol.session { phone.answer($0, as: fixture($0)) }
        let services = PublicServices(
            storeFolder: base.storeFolder, vault: base.vault, session: session, now: { phone.now },
            eventsFeed: base.eventsFeed, bannersAPI: base.bannersAPI, catalogURL: nil,
            fallbackRegion: base.fallbackRegion, loadGate: { _ in gate }, saveGate: base.saveGate,
            remoteArt: false, notifier: base.notifier, loadNotify: base.loadNotify, saveNotify: base.saveNotify,
            webPages: base.webPages, cloudKit: .noEntitlement, welcome: base.welcome, buildRequestPause: .zero)
        return (services, phone)
    }

    @Test func theNextLaunchShowsWhatTheAccountSaysNow() async throws {
        let (services, phone) = try services(for: .agents, ahead: Self.threeDays)
        let before = PublicStation(services: services)
        await before.start()
        await before.readAgents()
        #expect(before.inputs.today?.battery.current == 182)
        #expect(before.inputs.roster?.build(of: anby)?.value.level == 20)
        #expect(before.inputs.roster?.build(of: yixuan)?.value.level == 60)

        phone.setClockRight()
        let station = PublicStation(services: services)
        await station.start()
        await station.readAgents()

        let uid = try #require(station.inputs.uid)
        let roster = try #require(station.inputs.roster)
        #expect(station.inputs.today?.battery.current == 60)
        #expect(station.inputs.today?.readAt == phone.rightTime)
        #expect(station.inputs.now == phone.rightTime)
        #expect(station.inputs.stats?.activeDays == 346)
        #expect(roster.agents?.value.first { $0.id == anby }?.level == 30)
        #expect(roster.bangboos?.value.first { $0.name == "Butler" }?.level == 60)
        #expect(station.inputs.archive.endgame.shiyuCycles(of: uid).first?.cycle.outcome
            == .cleared(rating: .s, frontier: 7, score: 24_000))
        #expect(station.inputs.archive.endgame.assaultCycles(of: uid).first?.cycle.score == 16_000)
        #expect(roster.showcase?.player.nickname == "Renamed")
        #expect(roster.build(of: anby)?.value.level == 30)
    }

    @Test func comingBackToTheAppReadsTheAccountAndFeedsAgain() async throws {
        let (services, phone) = try services(for: .account, ahead: 3 * 3_600)
        let station = PublicStation(services: services)
        await station.start()
        #expect(station.inputs.today?.battery.current == 182)
        #expect(phone.feedReads == 1)

        phone.setClockRight()
        await station.resumed()

        #expect(station.inputs.today?.battery.current == 60)
        #expect(phone.feedReads == 2)
    }

    @Test func openingAnAgentReadsItsBuildAgain() async throws {
        let (services, phone) = try services(for: .agents, ahead: 3 * 3_600)
        let station = PublicStation(services: services)
        await station.start()
        await station.readAgents()
        #expect(station.inputs.roster?.build(of: anby)?.value.level == 20)

        phone.setClockRight()
        await station.readBuild(of: anby)

        #expect(station.inputs.roster?.build(of: anby)?.value.level == 30)
    }

    @Test func aRetrySetByTheFastClockHoldsUpNeitherTheBackgroundReadNorTheWatch() async throws {
        let base = try PublicFixture.services(for: .todayCheckIn)
        let retry = HoYoLABReadGate.retryLater(.offline, at: base.now().addingTimeInterval(Self.threeDays))
        let (services, phone) = try services(for: .todayCheckIn, ahead: 0, gate: retry)
        let station = PublicStation(services: services)

        #expect(await station.nextBackgroundRefresh == phone.rightTime.addingTimeInterval(30 * 60))
        #expect(await station.claimDailyCheckInForWatch(uid: fixtureRole.uid) == .claimed)
    }

    @Test func aPullImportStillVerifiesPity() async throws {
        // Four pages reach the last S-rank. The other channels answer empty, to keep the read short.
        var setup = PublicFixtureScene.pullsImport.setup
        let served = try #require(setup.pulls?.served)
        setup.pulls?.served = Array(served.filter { $0.channel == .exclusive }.prefix(64))
        let (services, phone) = try services(for: .pullsImport, setup: setup, ahead: 0)
        let station = PublicStation(services: services)
        await station.start()
        await station.write { [uid = fixtureRole.uid] in
            $0.pulls.recordSync(for: uid, at: phone.rightTime.addingTimeInterval(Self.threeDays))
        }

        station.importPulls(try #require(PublicFixture.pullsLink(named: "valid")))
        for _ in 0..<400 where station.pullImport.isReading { try await Task.sleep(for: .milliseconds(25)) }
        await station.addImportedPulls()

        #expect(station.inputs.archive.pulls.lastSyncedAt(for: fixtureRole.uid) == phone.rightTime)
        #expect(PullsHistoryBoard(station.inputs, channel: .exclusive).next == .guaranteed("Agent"))
    }
}
