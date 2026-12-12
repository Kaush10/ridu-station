#if DEBUG
import Foundation
import StationCore
import Synchronization

public enum PublicFixtureScene: String, CaseIterable, Sendable {
    case today
    case todayColdStart = "today-cold-start"
    case todaySignedOut = "today-signed-out"
    case todayVerify = "today-verify"
    case todayNearCap = "today-near-cap"
    case todayCapped = "today-capped"
    case todayCalm = "today-calm"
    case todayDayOne = "today-day-one"
    case todayCheckIn = "today-check-in"
    case todayCheckInStamping = "today-check-in-stamping"
    case todayCheckInStamped = "today-check-in-stamped"
    case todayPass = "today-pass"
    case todayPassWaiting = "today-pass-waiting"
    case todayPassUnverified = "today-pass-unverified"
    case todayPassStacked = "today-pass-stacked"
    case todayPassLastDay = "today-pass-last-day"
    case todayPassCalendar = "today-pass-calendar"
    case events
    case eventsAllClaimed = "events-all-claimed"
    case eventsUrgent = "events-urgent"
    case eventsCodes = "events-codes"
    case eventsCodesSealed = "events-codes-sealed"
    case eventsCodesStage2 = "events-codes-stage2"
    case eventsCodesCooldown = "events-codes-cooldown"
    case eventsCodesFinal = "events-codes-final"
    case eventsCodesAlreadyUsed = "events-codes-already-used"
    case eventsCodesAfterglow = "events-codes-afterglow"
    case eventsOffWeek = "events-off-week"
    case endgame
    case endgameNewReset = "endgame-new-reset"
    case endgameTallying = "endgame-tallying"
    case endgamePartial = "endgame-partial"
    case endgameFirstCycle = "endgame-first-cycle"
    case endgameUnlinked = "endgame-unlinked"
    case endgameColdStart = "endgame-cold-start"
    case endgameAdversity = "endgame-adversity"
    case endgameAfterglowSealed = "endgame-afterglow-sealed"
    case endgameAfterglowStage2 = "endgame-afterglow-stage2"
    case endgameAfterglowStage3 = "endgame-afterglow-stage3"
    case endgameTrophyShare = "endgame-trophy-share"
    case codex
    case codexComingDated = "codex-coming-dated"
    case codexOffline = "codex-offline"
    case agents
    case agentsBangboos = "agents-bangboos"
    case agentsColdStart = "agents-cold-start"
    case agentsEnkaOnly = "agents-enka-only"
    case agentsHoYoLABUngraded = "agents-hoyolab-ungraded"
    case agentsUnbuilt = "agents-unbuilt"
    case agentsPartial = "agents-partial"
    case agentsEmptyStarred = "agents-empty-starred"
    case agentsDiffFirst = "agents-diff-first"
    case agentsDiffRegression = "agents-diff-regression"
    case agentsKitCap = "agents-kit-cap"
    case agentsKitFloor = "agents-kit-floor"
    case pulls
    case pullsColdStart = "pulls-cold-start"
    case pullsSoftPity = "pulls-soft-pity"
    case pullsHardPity = "pulls-hard-pity"
    case pullsShortfall = "pulls-shortfall"
    case pullsShortfallClosed = "pulls-shortfall-closed"
    case pullsUnlinked = "pulls-unlinked"
    case pullsUrgent = "pulls-urgent"
    case pullsImport = "pulls-import"
    case pullsImportFetching = "pulls-import-fetching"
    case pullsImportExpired = "pulls-import-expired"
    case pullsImportBadLink = "pulls-import-bad-link"
    case pullsImportEmpty = "pulls-import-empty"
    case account
    case accountMulti = "account-multi"
    case accountColdStart = "account-cold-start"
    case accountExpired = "account-expired"
    case accountVerify = "account-verify"
    case accountOffline = "account-offline"
    case settings
    case accountSignIn = "account-sign-in"
    case accountUID = "account-uid"
    case widgetsPaused = "widgets-paused"

    public var link: PublicLink {
        switch self {
        case .today, .todayColdStart, .todaySignedOut, .todayVerify, .todayNearCap, .todayCapped, .todayCalm,
             .todayDayOne, .todayCheckIn:
            PublicLink(root: .today)
        case .todayPass, .todayPassWaiting, .todayPassUnverified, .todayPassStacked, .todayPassLastDay:
            PublicLink(root: .today, extras: ["deck": "pass"])
        case .todayPassCalendar:
            PublicLink(root: .today, extras: ["deck": "pass", "well": "calendar"])
        case .events, .eventsAllClaimed, .eventsUrgent, .eventsOffWeek:
            PublicLink(root: .events)
        case .eventsCodes:
            PublicLink(root: .events, sheet: .codes)
        case .eventsCodesSealed, .eventsCodesStage2, .eventsCodesCooldown, .eventsCodesFinal,
             .eventsCodesAlreadyUsed, .eventsCodesAfterglow, .todayCheckInStamping, .todayCheckInStamped:
            eventsCeremonyLink
        case .endgameFirstCycle:
            PublicLink(root: .endgame, detent: .expanded)
        case .endgame, .endgameNewReset, .endgameTallying, .endgamePartial, .endgameUnlinked, .endgameColdStart:
            PublicLink(root: .endgame)
        case .endgameAfterglowSealed, .endgameAfterglowStage2, .endgameAfterglowStage3, .endgameTrophyShare:
            endgameAfterglowLink
        case .endgameAdversity, .codex, .codexComingDated, .codexOffline:
            codexLink
        case .agents, .agentsBangboos, .agentsColdStart, .agentsEnkaOnly, .agentsHoYoLABUngraded, .agentsUnbuilt,
             .agentsPartial, .agentsEmptyStarred, .agentsDiffFirst, .agentsDiffRegression, .agentsKitCap, .agentsKitFloor:
            agentsLink
        case .pulls, .pullsColdStart, .pullsSoftPity, .pullsHardPity, .pullsShortfall, .pullsShortfallClosed,
             .pullsUnlinked, .pullsUrgent, .pullsImport, .pullsImportFetching, .pullsImportExpired,
             .pullsImportBadLink, .pullsImportEmpty:
            pullsLink
        case .account, .accountMulti, .accountColdStart, .accountExpired, .accountVerify, .accountOffline, .settings,
             .accountSignIn, .accountUID:
            accountLink
        case .widgetsPaused:
            PublicLink(root: .today)
        }
    }

    public var now: Date { PublicFixture.at(day: day, hour: 9, minute: 41) }

    var day: Int {
        switch self {
        case .eventsAllClaimed, .endgameTallying: 5
        case .eventsUrgent: 8
        case .pullsUrgent: 10
        case .endgameNewReset: 11
        case .eventsOffWeek: 12
        default: 4
        }
    }

    var setup: PublicFixture.Setup {
        var setup = PublicFixture.Setup()
        switch self {
        case .today, .events, .eventsCodes, .todayNearCap:
            setup.note = self == .todayNearCap ? "note-near-cap.json" : "note.json"
        case .todayColdStart:
            setup.account = false
            setup.history = false
        case .todaySignedOut:
            setup.note = "note-signed-out.json"
            setup.earlierRead = .init(hour: 6, minute: 29, battery: 182, fullAt: (12, 17), engagement: 120)
        case .todayVerify:
            setup.gate = .paused(.captchaRequired(retcode: 1034), since: PublicFixture.at(day: 4, hour: 8, minute: 53))
            setup.earlierRead = .init(hour: 8, minute: 53, battery: 174, fullAt: (15, 29), engagement: 400)
            setup.events = "events-patch-day.json"
        case .todayCapped:
            setup.note = "note-capped.json"
            setup.earlierRead = .init(hour: 8, minute: 35, battery: 237, fullAt: (8, 53), engagement: 400)
        case .todayCalm:
            setup.note = "note-calm.json"
            setup.checkIn = "checkin-info-signed.json"
            setup.assault = "hadal-mem-detail-closed.json"
            setup.claimed = PublicFixture.claimableEvents
            setup.redeemedToday = ["FINALITY34", "NEWERIDU34"]
        case .todayDayOne:
            setup.history = false
        case .todayCheckIn:
            setup.passActive = false
        case .todayPass, .todayPassCalendar:
            break
        case .todayPassWaiting:
            setup.passNote = .waiting
        case .todayPassUnverified:
            setup.passNote = .unverified
        case .todayPassStacked:
            setup.passNote = .stacked
        case .todayPassLastDay:
            setup.passNote = .lastDay
        case .todayCheckInStamping, .todayCheckInStamped,
             .eventsCodesSealed, .eventsCodesStage2, .eventsCodesCooldown, .eventsCodesFinal,
             .eventsCodesAlreadyUsed, .eventsCodesAfterglow:
            eventsCeremonySetup(&setup)
        case .eventsAllClaimed:
            setup.assault = "hadal-mem-detail-closed.json"
            setup.claimed = PublicFixture.claimableEvents
            setup.redeemedToday = ["FINALITY34", "NEWERIDU34"]
        case .eventsUrgent, .eventsOffWeek:
            setup.assault = "hadal-mem-detail-closed.json"
        case .endgame:
            setup.endgame = .init()
        case .endgameNewReset:
            setup.endgame = .init(shiyu: "endgame-shiyu-new-reset.json", shiyuPrevious: "endgame-shiyu.json",
                                  assault: "endgame-assault-new-reset.json", assaultPrevious: "endgame-assault.json")
        case .endgameTallying:
            setup.endgame = .init(assault: "hadal-mem-detail-closed.json", assaultPrevious: "endgame-assault.json")
        case .endgamePartial:
            setup.endgame = .init(shiyu: "endgame-shiyu-partial.json", assault: "endgame-assault-partial.json")
        case .endgameFirstCycle:
            setup.endgame = .init()
            setup.endgameHistory = .firstRead
        case .endgameUnlinked:
            setup.linked = false
        case .endgameColdStart:
            setup.account = false
            setup.history = false
        case .endgameAfterglowSealed, .endgameAfterglowStage2, .endgameAfterglowStage3, .endgameTrophyShare:
            endgameAfterglowSetup(&setup)
        case .endgameAdversity, .codex, .codexComingDated, .codexOffline:
            codexSetup(&setup)
        case .agents, .agentsBangboos, .agentsColdStart, .agentsEnkaOnly, .agentsHoYoLABUngraded, .agentsUnbuilt,
             .agentsPartial, .agentsEmptyStarred, .agentsDiffFirst, .agentsDiffRegression, .agentsKitCap, .agentsKitFloor:
            agentsSetup(&setup)
        case .pulls, .pullsColdStart, .pullsSoftPity, .pullsHardPity, .pullsShortfall, .pullsShortfallClosed,
             .pullsUnlinked, .pullsUrgent, .pullsImport, .pullsImportFetching, .pullsImportExpired,
             .pullsImportBadLink, .pullsImportEmpty:
            pullsSetup(&setup)
        case .account, .accountMulti, .accountColdStart, .accountExpired, .accountVerify, .accountOffline, .settings,
             .accountSignIn, .accountUID:
            accountSetup(&setup)
        case .widgetsPaused:
            widgetsSetup(&setup)
        }
        if setup.endgame != nil, setup.endgameHistory == nil { setup.endgameHistory = .season }
        return setup
    }
}

public enum PublicFixture {
    static let region = ServerRegion.america
    static let role = GameRole(uid: GameUID(rawValue: "1000000042")!, region: region, nickname: "Proxy", level: 60)
    static let jar = HoYoLABCookieJar(cookieHeader:
        "ltoken_v2=fixture-ltoken; ltuid_v2=200000042; cookie_token_v2=fixture-cookie-token; account_mid_v2=fixture-mid")!
    nonisolated static let catalogURL = URL(string: "https://catalog.stationpublic.invalid/catalog.json")!
    static let claimableEvents = [
        "Lost in a Theatrical Dream", "All-New Program", "Enter the Knight", "Labyrinth: Auction Tycoon",
        "Special Visitor", "Potential Hypothesis",
    ]
    static let versionStart = "2026-12-02 15:00:00"

    struct Setup {
        struct EarlierRead {
            let hour: Int
            let minute: Int
            let battery: Int
            let fullAt: (hour: Int, minute: Int)
            let engagement: Int
        }

        var account = true
        var linked = true
        var history = true
        var gate = HoYoLABReadGate.open
        var earlierRead: EarlierRead?
        var note = "note.json"
        var checkIn = "checkin-info.json"
        var assault = "hadal-mem-detail-v2.json"
        var events = "events.json"
        var claimed = ["Special Visitor", "Potential Hypothesis"]
        var redeemedToday: [String] = []
        var endgame: EndgameFiles?
        var endgameHistory: EndgameHistory?
        var endgameAfterglow: EndgameAfterglowFixture?
        var agents: AgentsSetup?
        var pulls: PullsSetup?
        var accountSheet: AccountSetup?
        var comingFile: String?
        var codexOffline = false
        var includeAdversity = false
        var passActive = true
        var passNote = PassNote.asRead
        var ceremonyCodes = false
        var remoteArt = false
    }

    /// The Inter-Knot Pass a scene's note reports, as seconds left from 9:41 on Dec 4.
    nonisolated enum PassNote: Sendable {
        case asRead, inactive, waiting, unverified, stacked, lastDay

        var memberCard: [String: Any]? {
            switch self {
            case .asRead: nil
            case .inactive: ["is_open": false, "member_card_state": "MemberCardStateNo", "exp_time": "0"]
            case .waiting: ["is_open": true, "member_card_state": "MemberCardStateNo", "exp_time": "1592340"]
            case .unverified: ["is_open": true, "exp_time": "1592340"]
            case .stacked: ["is_open": true, "member_card_state": "MemberCardStateACK", "exp_time": "4184340"]
            case .lastDay: ["is_open": true, "member_card_state": "MemberCardStateACK", "exp_time": "37140"]
            }
        }
    }

    /// A fixture scene's services. Pins the default time zone to the scene's server so times read consistently on
    /// any Mac, and writes the scene's archive into a fresh temporary store. `checkInLatency` holds each HoYoLAB
    /// check-in reply that many seconds and `latency` every reply, like a slow network on launch; `offline` fails
    /// every request as if the phone had no connection. `warmCache` leaves the launch cache an earlier session would
    /// have: the feeds and the check-in, as the scene's network serves them.
    public static func services(for scene: PublicFixtureScene, remoteArt: Bool = false, checkInLatency: Double = 0,
                                latency: Double = 0, offline: Bool = false, warmCache: Bool = false)
        throws -> PublicServices {
        NSTimeZone.default = region.timeZone
        var setup = scene.setup
        setup.remoteArt = remoteArt
        let now = scene.now
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "StationPublicFixture/\(scene.rawValue)-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let seeded = try archive(setup, now: now)
        try JSONEncoder().encode(seeded).write(to: folder.appending(path: StationPublicStore.archiveFileName))
        try recordExport(setup, seeded, in: folder)
        let vault = PublicKeychainVault(storage: MemorySecretStorage())
        if setup.account, setup.linked {
            try vault.save(jar)
            if setup.accountSheet?.multiAccount == true {
                try vault.save(AccountSetup.secondJar)
            }
        }
        let gate = setup.gate
        let (notifier, notify) = accountServices(setup)
        if warmCache {
            seedLaunchCache(PublicLaunchCache(folder: folder.appending(path: "CompanionCache/Launch", directoryHint: .isDirectory)),
                            router: accountRouter(setup), linked: setup.account && setup.linked, now: now)
        }
        let requestRouter: @Sendable (URLRequest) -> FixtureReply?
        if setup.codexOffline || offline {
            requestRouter = { _ in .failure(.notConnectedToInternet) }
        } else if checkInLatency > 0 || latency > 0 {
            let router = accountRouter(setup)
            requestRouter = { request in
                let reply = router(request)
                let checkIn = request.url?.host() == "sg-public-api.hoyolab.com"
                let delay = latency + (checkIn ? checkInLatency : 0)
                guard delay > 0, let reply else { return reply }
                return .late(delay, reply)
            }
        } else {
            requestRouter = accountRouter(setup)
        }
        let prepareCache: (@Sendable (URL) async -> Void)?
        if setup.codexOffline {
            prepareCache = { @Sendable directory in
                await seedOfflineCompanionCache(in: directory, remoteArt: remoteArt)
            }
        } else {
            prepareCache = nil
        }
        return PublicServices(storeFolder: folder, vault: vault,
                              session: PublicFixtureProtocol.session(answering: requestRouter),
                              now: { now },
                              eventsFeed: PublicEventsFeedClient.feedURL,
                              bannersAPI: PublicBannersFeedClient.apiURL,
                              catalogURL: catalogURL,
                              fallbackRegion: region,
                              loadGate: { _ in gate },
                              saveGate: { _, _ in },
                              remoteArt: remoteArt,
                              notifier: notifier, loadNotify: notify.load, saveNotify: notify.save,
                              webPages: webPages, cloudKit: .noEntitlement,
                              prepareCompanionCache: prepareCache,
                              buildRequestPause: .zero)
    }

    /// What an earlier session's reads would have left in the launch cache.
    private static func seedLaunchCache(_ cache: PublicLaunchCache, router: (URLRequest) -> FixtureReply?, linked: Bool,
                                        now: Date) {
        func body(_ url: URL) -> Data? {
            switch router(URLRequest(url: url)) {
            case .file(let name): FixtureFiles.data(name)
            case .data(let data): data
            default: nil
            }
        }
        try? FileManager.default.createDirectory(at: cache.folder, withIntermediateDirectories: true)
        try? body(PublicEventsFeedClient.feedURL)?.write(to: cache.events)
        try? FixtureFiles.data("banners.json")?.write(to: cache.banners)
        guard linked else { return }
        let checkIn = URL(string: "https://sg-public-api.hoyolab.com/event/luna/zzz/os")!
        func payload(_ data: Data?) -> [String: Any]? {
            (data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any])?["data"] as? [String: Any]
        }
        guard let info = payload(body(checkIn.appending(path: "info"))),
              let total = info["total_sign_day"] as? Int, let signed = info["is_sign"] as? Bool else { return }
        let awards = payload(body(checkIn.appending(path: "home")))?["awards"] as? [[String: Any]] ?? []
        let rewards = awards.compactMap { award in
            (award["name"] as? String).flatMap { name in (award["cnt"] as? Int).map { CheckIn.Reward(name: name, count: $0) } }
        }
        cache.keep(CheckIn(signedToday: signed, totalDays: total, rewards: rewards), for: jar.accountID,
                   on: region.clock.day(containing: now))
    }

    static func at(day: Int, hour: Int, minute: Int, month: Int = 12) -> Date {
        let wall = EventTime.WallClock(year: 2026, month: month, day: day, hour: hour, minute: minute, second: 0)!
        return wall.instant(atUTCOffset: region.utcOffsetSeconds)
    }

    static func eventID(_ name: String) -> String { "\(name)@\(versionStart)" }

    static func archive(_ setup: Setup, now: Date) throws -> PublicArchive {
        var archive = PublicArchive()
        guard setup.account else { return archive }
        archive.profiles.upsert(role, linkedAccount: setup.linked ? jar.accountID : nil)
        try archive.profiles.select(role.uid)
        if let agents = setup.agents { try seed(agents, on: &archive) }
        if CodexDrawerFixture.matches("08.8b") || CodexDrawerFixture.matches("08.8c") {
            let agent = AgentID(1371)
            let engine = EquippedEngine(id: 14137, rarity: .s, level: 60, modification: 5, refinement: 2)
            if let build = AgentBuild(agentID: agent, source: .hoyolab, level: 60, mindscape: 0, engine: engine,
                                      discs: [], skills: [:], stats: [:]) {
                archive.recordBuilds([build], for: role.uid, readAt: now)
            }
        }
        if setup.history {
            try seedHistory(&archive, before: region.clock.day(containing: now), milestones: setup.agents == nil)
            for name in setup.claimed {
                archive.claims.setClaimed(true, eventID: eventID(name), for: role.uid)
            }
            try archive.setNotoriousHuntClears(3, for: role.uid, at: now)
            for code in setup.redeemedToday.compactMap(CodeRedemption.Code.init) {
                archive.claims.logRedemption(of: code, answer: .redeemed, at: at(day: 4, hour: 9, minute: 12),
                                             for: role.uid)
            }
        }
        if let read = setup.earlierRead {
            try record(read, on: &archive)
        }
        seedEndgame(setup.endgameHistory ?? .none, into: &archive)
        seedEndgameAfterglow(setup.endgameAfterglow, into: &archive)
        if setup.includeAdversity {
            let adversityRun = AssaultCycle.Run(
                boss: "Clockwork Sentinel", stars: 3, score: 24_800,
                buffs: [.init(name: "Heartcrusher", text: "Stun DMG +35%.", icon: nil)],
                team: team(butcherTeam, penguinboo)
            )
            let openCycle = AssaultCycle(
                id: 1023, opens: at(day: 21, hour: 4, minute: 0, month: 11), closes: at(day: 5, hour: 4, minute: 0),
                stars: 6, score: 14_920,
                runs: [
                    run("Corrupted Overlord Pompey", 3, 7_240, pompeyTeam, paperboo),
                    run("Dead End Butcher", 2, 4_860, butcherTeam, penguinboo),
                    run("Typhon Destroyer", 1, 2_820, typhonTeam, 53002),
                ],
                topRankBasisPoints: 1_840, hasHard: true, hardChallenges: [adversityRun], hardRankPercent: 4.2
            )
            archive.endgame.recordAssaultRead([openCycle], for: role.uid, readAt: now)
        }
        if let pulls = setup.pulls { seed(pulls, on: &archive, now: now) }
        try seedAccount(setup, on: &archive)
        return archive
    }

    static func seedHistory(_ archive: inout PublicArchive, before today: GameDay, milestones: Bool = true) throws {
        let first = GameDay(year: 2026, month: 6, day: 1)!
        for index in 0..<(today.index - first.index) {
            let day = first.adding(days: index)
            let engagement: Int
            switch index {
            case _ where index % 12 == 0: engagement = 0
            case _ where index % 6 == 0: continue
            case _ where index % 5 == 2: engagement = 260
            default: engagement = 400
            }
            let readAt = region.clock.start(of: day).addingTimeInterval(8 * 3600)
            try archive.recordToday(snapshot(at: readAt, battery: 120, fullAt: readAt.addingTimeInterval(43_200),
                                             engagement: engagement, claimed: index % 9 != 4))
        }
        for (agent, days) in milestones ? Self.milestones : [] {
            for (step, day) in days.enumerated() {
                archive.builds.record(try buildSnapshot(agent: agent, on: day, step: step), for: role.uid)
            }
        }
        _ = archive.pulls.merge(pulls, for: role.uid)
        archive.claims.logRedemption(of: CodeRedemption.Code(rawValue: "STATION2DEC")!, answer: .redeemed,
                                     at: at(day: 2, hour: 20, minute: 12), for: role.uid)
    }

    static func record(_ read: Setup.EarlierRead, on archive: inout PublicArchive) throws {
        let readAt = at(day: 4, hour: read.hour, minute: read.minute)
        try archive.recordToday(snapshot(at: readAt, battery: read.battery,
                                         fullAt: at(day: 4, hour: read.fullAt.hour, minute: read.fullAt.minute),
                                         engagement: read.engagement, weekly: (700, 2), scratched: true))
        archive.endgame.recordAssaultRead([assault], for: role.uid, readAt: readAt)
        archive.endgame.recordShiyuRead([shiyu], for: role.uid, readAt: readAt)
    }

    static func snapshot(at readAt: Date, battery: Int, fullAt: Date, engagement: Int,
                         weekly: (ridu: Int, lostVoid: Int)? = nil, scratched: Bool = false,
                         claimed: Bool? = nil) -> TodaySnapshot {
        let reset = region.clock.nextWeeklyReset(after: readAt)
        return TodaySnapshot(uid: role.uid, readAt: readAt,
                             battery: BatteryReading(current: battery, max: 240, fullAt: fullAt,
                                                     provenance: .live(readAt: readAt)),
                             engagement: .init(current: engagement, max: 400),
                             scratchCard: scratched ? .scratched : .available, videoStore: .running,
                             interKnotPass: .active(expiresAt: at(day: 22, hour: 20, minute: 0)),
                             riduWeekly: weekly.map { .init(meter: .init(current: $0.ridu, max: 1300), resetsAt: reset) },
                             lostVoidBounty: weekly.map { .init(meter: .init(current: $0.lostVoid, max: 4), resetsAt: reset) },
                             memberCardClaimedToday: claimed)
    }

    static let assault = AssaultCycle(
        id: 1023, opens: at(day: 21, hour: 4, minute: 0, month: 11), closes: at(day: 5, hour: 4, minute: 0),
        stars: 6, score: 14_920,
        runs: [.init(boss: "Pompey", stars: 3, score: 6050), .init(boss: "Dead End Butcher", stars: 2, score: 5120),
               .init(boss: "Typhon Destroyer", stars: 1, score: 3750)])

    static let shiyu = ShiyuCycle(id: 62031, opens: at(day: 27, hour: 4, minute: 0, month: 11),
                                  closes: at(day: 11, hour: 3, minute: 59).addingTimeInterval(59),
                                  outcome: .cleared(rating: .s, frontier: 7, score: 21_300))

    static let milestones: [(AgentID, [GameDay])] = [
        (AgentID(1371), ["2026-06-10", "2026-08-02", "2026-10-15", "2026-12-01"]),
        (AgentID(1091), ["2026-06-03", "2026-07-01", "2026-08-20", "2026-09-30", "2026-11-12"]),
        (AgentID(1261), ["2026-07-05", "2026-09-03", "2026-10-28", "2026-11-20"]),
        (AgentID(1191), ["2026-06-20", "2026-07-18", "2026-09-14", "2026-11-03"]),
    ].map { agent, days in (agent, days.compactMap { GameDay($0) }) }

    static func buildSnapshot(agent: AgentID, on day: GameDay, step: Int) throws -> BuildSnapshot {
        let takenAt = region.clock.start(of: day).addingTimeInterval(14 * 3600)
        let wire: [String: Any] = [
            "agentID": agent.rawValue, "takenAt": takenAt.timeIntervalSinceReferenceDate,
            "contentHash": "fixture-\(agent.rawValue)-\(step)",
        ]
        return try JSONDecoder().decode(BuildSnapshot.self, from: JSONSerialization.data(withJSONObject: wire))
    }

    static let pulls: [PullRecord] = (0...62).map { index in
        let time = at(day: 1, hour: 12, minute: 0).addingTimeInterval(Double(index) * 60)
        let id = PullID(rawValue: 1_764_600_000_000_000 + UInt64(index))
        switch index {
        case 0: return PullRecord(id: id, channel: .exclusive, itemID: 1191, name: "Ellen", kind: .agent,
                                  rarity: .s, time: time)
        case _ where index % 10 == 0: return PullRecord(id: id, channel: .exclusive, itemID: 1011, name: "Anby",
                                                        kind: .agent, rarity: .a, time: time)
        default: return PullRecord(id: id, channel: .exclusive, itemID: 12_001, name: "Steel Cushion",
                                   kind: .wEngine, rarity: .b, time: time)
        }
    }

    nonisolated struct Files: Sendable {
        let note: String
        let checkIn: String
        let roster: String
        let shiyu: String
        let shiyuPrevious: String
        let assault: String
        let assaultPrevious: String
        let events: String
        let catalogGeneratedAt: Date
        var agents: AgentsSetup?
        var pulls: PullsSetup?
        var accountSheet: AccountSetup?
        var comingFile: String?
        var codexOffline = false
        var includeAdversity = false
        var passActive = true
        var passNote = PassNote.asRead
        var ceremonyCodes = false
        var endgameAfterglow: EndgameAfterglowFixture?
        let agentDrawerWiki: Bool
        var remoteArt = false
    }

    nonisolated static func router(_ files: Files) -> @Sendable (URLRequest) -> FixtureReply? {
        let ledger = FixtureLedger()
        return { request in
            guard let url = request.url, let host = url.host() else { return nil }
            let path = url.path()
            switch host {
            case "api-account-os.hoyolab.com":
                return .file("game-roles.json")
            case "sg-act-public-api.hoyolab.com":
                if let agents = files.agents, let reply = agents.reply(to: url) { return reply }
                let previous = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
                    .first { $0.name == "schedule_type" }?.value == HoYoLABPublicClient.Schedule.previous.rawValue
                if files.endgameAfterglow != nil, !previous, path.hasSuffix("/hadal_mem_detail_v2"),
                   let data = assaultAfterglowData() {
                    return .data(files.remoteArt ? resolvingRemoteEndgameArt(data) : data)
                }
                if files.includeAdversity, !previous, path.hasSuffix("/hadal_mem_detail_v2"),
                   let data = assaultWithAdversityData() {
                    return .data(files.remoteArt ? resolvingRemoteEndgameArt(data) : data)
                }
                if let card = files.passNote.memberCard, path.hasSuffix("/note"),
                   let data = noteData(from: files.note, memberCard: card) {
                    return .data(data)
                }
                let records = [
                    "/note": files.note, "/index": "index.json", "/avatar/basic": files.roster,
                    "/buddy/info": "buddy-info.json", "/hadal_info_v2": previous ? files.shiyuPrevious : files.shiyu,
                    "/hadal_mem_detail_v2": previous ? files.assaultPrevious : files.assault,
                ]
                if let match = records.first(where: { path.hasSuffix($0.key) }) {
                    if files.remoteArt,
                       match.key == "/hadal_info_v2" || match.key == "/hadal_mem_detail_v2",
                       let data = FixtureFiles.data(match.value) {
                        return .data(resolvingRemoteEndgameArt(data))
                    }
                    return .file(match.value)
                }
                return nil
            case "enka.network":
                return files.agents?.showcaseReply
            case "sg-public-api.hoyolab.com":
                if path.hasSuffix("/zzz/os/info") { return .file(ledger.signed ? "checkin-info-signed.json" : files.checkIn) }
                if path.hasSuffix("/zzz/os/home") {
                    if !files.passActive, let data = checkInRitualHomeData() { return .data(data) }
                    return .file("checkin-home.json")
                }
                if path.hasSuffix("/zzz/os/sign") {
                    ledger.sign()
                    return .file("checkin-sign.json")
                }
                return nil
            case "public-operation-nap.hoyoverse.com":
                let code = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
                    .first { $0.name == "cdkey" }?.value ?? ""
                return .file("redeem-\(redeemAnswers[code] ?? "invalid").json")
            case "public-operation-nap-sg.hoyoverse.com":
                return path.hasSuffix("/getGachaLog") ? files.pulls?.reply(to: url) : nil
            case "starrailassistant.top":
                return .file(files.events)
            case "bbs-api-os.hoyolab.com":
                return riduStrollReply()
            case "static.wikia.nocookie.net" where files.remoteArt && path.contains("Inter-Knot_Membership_Ticket"):
                return .network
            case "zenless-zone-zero.fandom.com":
                if files.agentDrawerWiki, let reply = agentDrawerWikiReply(for: url) { return reply }
                return codexWikiReply(for: url, remoteArt: files.remoteArt) ?? .file("banners.json")
            case catalogURL.host():
                return catalogData(generatedAt: files.catalogGeneratedAt, ceremonyCodes: files.ceremonyCodes,
                                   comingFile: files.comingFile).map(FixtureReply.data)
            default:
                return nil
            }
        }
    }

    nonisolated static let redeemAnswers = [
        "FINALITY34": "redeemed", "NEWERIDU34": "already-redeemed", "STATION2DEC": "already-redeemed",
        "NOVEMBER23ZZ": "expired", "HOLLOWDAY": "expired", "LIVE34FINALE": "expired",
    ]

    nonisolated static func noteData(from file: String, memberCard: [String: Any]) -> Data? {
        guard let data = FixtureFiles.data(file),
              var root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              var payload = root["data"] as? [String: Any]
        else { return nil }
        payload["member_card"] = memberCard
        root["data"] = payload
        return try? JSONSerialization.data(withJSONObject: root)
    }

    nonisolated static func checkInRitualHomeData() -> Data? {
        let awards: [[String: Any]] = [
            ["icon": "", "name": "Polychrome", "cnt": 20],
            ["icon": "", "name": "Dennies", "cnt": 5_000],
            ["icon": "", "name": "Official Investigator Log", "cnt": 2],
            ["icon": "", "name": "Polychrome", "cnt": 20],
            ["icon": "", "name": "W-Engine Power Supply", "cnt": 3],
            ["icon": "", "name": "Dennies", "cnt": 8_000],
            ["icon": "", "name": "Official Investigator Log", "cnt": 3],
        ]
        let body: [String: Any] = [
            "retcode": 0, "message": "OK",
            "data": ["month": 12, "biz": "nap", "resign": false, "awards": awards],
        ]
        return try? JSONSerialization.data(withJSONObject: body)
    }

    nonisolated static func catalogData(generatedAt: Date, ceremonyCodes: Bool = false, comingFile: String? = nil) -> Data? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let bundled = PublicCatalog.bundled
        let coming: [ComingAgent]
        if let comingFile {
            guard let wire = FixtureFiles.data(comingFile),
                  let entries = try? decoder.decode([ComingAgent].self, from: wire) else { return nil }
            coming = entries
        } else {
            coming = bundled.coming
        }
        let codes: [RedemptionCodeEntry]
        if ceremonyCodes {
            codes = ceremonyCodeEntries()
        } else if let wire = FixtureFiles.data("codes.json"),
                  let decoded = try? decoder.decode([RedemptionCodeEntry].self, from: wire) {
            codes = decoded
        } else {
            return nil
        }
        guard let catalog = try? PublicCatalog(generatedAt: generatedAt, agents: bundled.agents,
                                               wEngines: bundled.wEngines, bangboos: bundled.bangboos,
                                               discSets: bundled.discSets, coming: coming, codes: codes,
                                               endgame: endgameCatalog, standardPool: bundled.standardPool)
        else { return nil }
        return try? encoder.encode(catalog)
    }
}

extension PublicFixture.Setup {
    var files: PublicFixture.Files {
        PublicFixture.Files(note: note, checkIn: checkIn,
                            roster: endgame == nil ? "avatar-basic.json" : "endgame-avatar-basic.json",
                            shiyu: endgame?.shiyu ?? "hadal-info-v2.json",
                            shiyuPrevious: endgame?.shiyuPrevious ?? "hadal-info-v2.json",
                            assault: endgame?.assault ?? assault, assaultPrevious: endgame?.assaultPrevious ?? assault,
                            events: events, catalogGeneratedAt: PublicCatalog.bundled.generatedAt.addingTimeInterval(1),
                            agents: agents, pulls: pulls, comingFile: comingFile,
                            codexOffline: codexOffline, includeAdversity: includeAdversity, passActive: passActive,
                            passNote: passActive ? passNote : .inactive, ceremonyCodes: ceremonyCodes, endgameAfterglow: endgameAfterglow,
                            agentDrawerWiki: remoteArt && ["04.5", "04.11", "04.12"].contains(AgentDrawerFixture.board ?? ""),
                            remoteArt: remoteArt)
    }
}

nonisolated final class FixtureLedger: Sendable {
    private let state = Mutex(false)

    var signed: Bool { state.withLock { $0 } }

    func sign() {
        state.withLock { $0 = true }
    }
}
#endif
