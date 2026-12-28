import Foundation

/// What the widgets and Live Activities read: every profile on the phone, built from the archive, plus the facts
/// only the running app knows (`PublicWidgetFacts`). Version 1 held the selected profile's facts at the top level;
/// it still decodes, as a one-profile snapshot.
public struct PublicWidgetSnapshot: Hashable, Codable, Sendable {
    public static let fileName = "widget-snapshot.json"
    public static let schemaVersion = 2

    public struct Account: Hashable, Codable, Sendable {
        public let uid: GameUID
        public let nickname: String
        public let region: ServerRegion
    }

    public struct Dailies: Hashable, Codable, Sendable {
        public let gameDay: GameDay
        public let resetsAt: Date
        public let engagement: TodaySnapshot.Meter
        public let scratchCard: TodaySnapshot.ScratchCard
        public let videoStore: TodaySnapshot.VideoStore?
    }

    public struct Weekly: Hashable, Codable, Sendable {
        public let notoriousHunt: NotoriousHuntWeek?
        public let ridu: TodaySnapshot.Weekly?
        public let lostVoidBounty: TodaySnapshot.Weekly?
    }

    public struct Shiyu: Hashable, Codable, Sendable {
        public let cycleID: Int
        public let closes: Date
        public let outcome: ShiyuCycle.Outcome
        public var rank: Int?
        public var seconds: Int?

        public var frontier: Int {
            switch outcome {
            case .notAttempted: 0
            case .reached(let count), .cleared(_, let count, _): count
            }
        }

        public var rating: ShiyuCycle.Rating? {
            if case .cleared(let rating, _, _) = outcome { rating } else { nil }
        }

        public var score: Int? {
            if case .cleared(_, _, let score) = outcome { score } else { nil }
        }
    }

    public struct Assault: Hashable, Codable, Sendable {
        public let cycleID: Int
        public let closes: Date
        public let stars: Int
        public let maxStars: Int
        public let score: Int
        public var percent: Double?
        public var runs: [Trial]?
    }

    public struct Trial: Hashable, Codable, Sendable {
        public let name: String?
        public let stars: Int
        public let score: Int

        public init(_ run: AssaultCycle.Run) {
            name = run.boss.contains("???") || run.boss.isEmpty ? nil : String(run.boss.prefix(48))
            stars = run.stars
            score = run.score
        }
    }

    public struct Endgame: Hashable, Codable, Sendable {
        public let shiyu: Shiyu?
        public let assault: Assault?
    }

    public struct Profile: Hashable, Codable, Sendable, Identifiable {
        public let account: Account
        public let linked: Bool
        public let readAt: Date?
        public let battery: BatteryReading?
        public let dailies: Dailies?
        public let weekly: Weekly?
        public let endgame: Endgame?
        public var pass: TodaySnapshot.InterKnotPass?

        public var id: GameUID { account.uid }
    }

    public struct DoubleDrop: Hashable, Codable, Sendable {
        public let kind: EventKind.DoubleDrop
        public let window: EventWindow
    }

    /// Today's check-in, read for one profile: its lamp lights only on that game day.
    public struct CheckInDay: Hashable, Codable, Sendable {
        public let uid: GameUID
        public let gameDay: GameDay
        public let signed: Bool

        public init(uid: GameUID, gameDay: GameDay, signed: Bool) {
            self.uid = uid
            self.gameDay = gameDay
            self.signed = signed
        }
    }

    public enum ReadStatus: Hashable, Sendable {
        case unread
        case live(readAt: Date)
        /// Reads are paused (signed out, verify, private chronicle) or the profile is no longer linked: the
        /// numbers are projected from the last read.
        case estimate(lastRead: Date)
    }

    public let schemaVersion: Int
    public let selectedUID: GameUID?
    public let profiles: [Profile]
    public let doubleDrops: [DoubleDrop]?
    public let assaultWindow: CatalogEndgame.Window?
    public let checkIn: CheckInDay?
    public let readsPausedSince: Date?
    private let authenticatedUIDs: [GameUID]?
    private let pausedUIDs: [GameUID]?

    public init(archive: PublicArchive, facts: PublicWidgetFacts) {
        schemaVersion = Self.schemaVersion
        let selectedUID = archive.profiles.selectedUID
        self.selectedUID = selectedUID
        let profiles = archive.profiles.all.map { profile in
            let linked = profile.linkedAccount != nil && (facts.authenticatedUIDs?.contains(profile.uid) ?? true)
            return Self.profile(profile, in: archive, linked: linked)
        }
        self.profiles = profiles
        doubleDrops = facts.doubleDrops
        assaultWindow = facts.assaultWindow
        checkIn = facts.checkIn.flatMap { day in
            day.uid == selectedUID && profiles.contains { $0.id == day.uid && $0.linked } ? day : nil
        }
        readsPausedSince = facts.readsPausedSince
        authenticatedUIDs = facts.authenticatedUIDs
        pausedUIDs = facts.pausedUIDs
    }

    func facts(for uid: GameUID?, linkChanged: Bool = false) -> PublicWidgetFacts {
        let sameProfile = selectedUID == uid && !linkChanged
        return PublicWidgetFacts(doubleDrops: doubleDrops, assaultWindow: sameProfile ? assaultWindow : nil,
                                 checkIn: sameProfile ? checkIn : nil, readsPausedSince: sameProfile ? readsPausedSince : nil,
                                 authenticatedUIDs: authenticatedUIDs, pausedUIDs: pausedUIDs)
    }

    public var selected: Profile? { profile(selectedUID) }

    public static func results(of uid: GameUID, in archive: PublicArchive) -> Endgame? {
        let shiyu = archive.endgame.shiyuCycles(of: uid).first.map { listed in
            Shiyu(cycleID: listed.cycle.id, closes: listed.cycle.closes, outcome: listed.cycle.outcome,
                  rank: listed.cycle.topRankBasisPoints, seconds: listed.cycle.clearSeconds)
        }
        let assault = archive.endgame.assaultCycles(of: uid).first.map { listed in
            Assault(cycleID: listed.cycle.id, closes: listed.cycle.closes, stars: listed.cycle.stars,
                    maxStars: AssaultCycle.maxStars, score: listed.cycle.score,
                    percent: listed.cycle.rankPercent, runs: listed.cycle.runs.isEmpty ? nil : listed.cycle.runs.prefix(3).map(Trial.init))
        }
        return shiyu == nil && assault == nil ? nil : Endgame(shiyu: shiyu, assault: assault)
    }

    /// The profile a widget asked for, or the selected one when it asked for none (or for one no longer here).
    public func profile(_ uid: GameUID?) -> Profile? {
        profiles.first { $0.id == uid } ?? profiles.first { $0.id == selectedUID } ?? profiles.first
    }

    public func readStatus(of profile: Profile) -> ReadStatus {
        guard let readAt = profile.readAt else { return .unread }
        let paused = pausedUIDs?.contains(profile.id) == true || (profile.id == selectedUID && readsPausedSince != nil)
        return profile.linked && !paused ? .live(readAt: readAt) : .estimate(lastRead: readAt)
    }

    /// Whether the profile has checked in on the game day holding `now`; nil when the app hasn't read it that day.
    public func checkedIn(_ profile: Profile, at now: Date) -> Bool? {
        guard let checkIn, checkIn.uid == profile.id,
              checkIn.gameDay == profile.account.region.clock.day(containing: now) else { return nil }
        return checkIn.signed
    }

    /// The double drop running at `now` on `region`, the soonest to end first.
    public func activeDoubleDrop(at now: Date, on region: ServerRegion) -> DoubleDrop? {
        (doubleDrops ?? [])
            .filter { $0.window.status(at: now, on: region) == .active }
            .min { $0.window.interval(on: region).end < $1.window.interval(on: region).end }
    }

    private static func profile(_ profile: PublicProfile, in archive: PublicArchive, linked: Bool) -> Profile {
        let uid = profile.uid
        let today = archive.today[uid]
        let clock = profile.clock
        let dailies = today.map { today in
            let day = clock.day(containing: today.readAt)
            return Dailies(gameDay: day, resetsAt: clock.start(of: day.adding(days: 1)), engagement: today.engagement,
                           scratchCard: today.scratchCard, videoStore: today.videoStore)
        }
        let hunt = archive.claims.storedNotoriousHunt(of: uid)
        let weekly = today == nil && hunt == nil ? nil
            : Weekly(notoriousHunt: hunt, ridu: today?.riduWeekly, lostVoidBounty: today?.lostVoidBounty)
        return Profile(account: Account(uid: uid, nickname: profile.role.nickname, region: profile.role.region),
                       linked: linked, readAt: today?.readAt, battery: today?.battery,
                       dailies: dailies, weekly: weekly,
                       endgame: results(of: uid, in: archive),
                       pass: today?.interKnotPass)
    }

    public static func read(from folder: URL) -> PublicWidgetSnapshot? {
        guard let data = try? StoreFiles.read(folder.appending(path: fileName)) else { return nil }
        return try? decode(data)
    }

    static func decode(_ data: Data) throws -> PublicWidgetSnapshot {
        try StoreFiles.decoder(dates: .iso8601).decode(PublicWidgetSnapshot.self, from: data)
    }

    func encoded() throws -> Data {
        try StoreFiles.encoder(dates: .iso8601).encode(self)
    }
}

extension PublicWidgetSnapshot {
    private enum CodingKeys: String, CodingKey {
        case schemaVersion, selectedUID, profiles, doubleDrops, assaultWindow, checkIn, readsPausedSince
        case authenticatedUIDs, pausedUIDs
    }

    private enum VersionOneKeys: String, CodingKey {
        case account, readAt, battery, dailies, weekly, endgame
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        guard schemaVersion == 1 || schemaVersion == Self.schemaVersion else {
            throw DecodingError.dataCorruptedError(forKey: .schemaVersion, in: c,
                                                   debugDescription: "Unsupported widget snapshot version")
        }
        doubleDrops = try c.decodeIfPresent([DoubleDrop].self, forKey: .doubleDrops)
        assaultWindow = try c.decodeIfPresent(CatalogEndgame.Window.self, forKey: .assaultWindow)
        checkIn = try c.decodeIfPresent(CheckInDay.self, forKey: .checkIn)
        readsPausedSince = try c.decodeIfPresent(Date.self, forKey: .readsPausedSince)
        authenticatedUIDs = try c.decodeIfPresent([GameUID].self, forKey: .authenticatedUIDs)
        pausedUIDs = try c.decodeIfPresent([GameUID].self, forKey: .pausedUIDs)
        if schemaVersion == Self.schemaVersion || c.contains(.profiles) {
            profiles = try c.decode([Profile].self, forKey: .profiles)
            selectedUID = try c.decodeIfPresent(GameUID.self, forKey: .selectedUID)
            let ids = Set(profiles.map(\.id))
            guard ids.count == profiles.count, selectedUID.map(ids.contains) ?? true else {
                throw DecodingError.dataCorruptedError(forKey: .profiles, in: c, debugDescription: "Invalid widget profiles")
            }
            return
        }
        let v1 = try decoder.container(keyedBy: VersionOneKeys.self)
        guard let account = try v1.decodeIfPresent(Account.self, forKey: .account) else {
            profiles = []
            selectedUID = nil
            return
        }
        let battery = try v1.decodeIfPresent(BatteryReading.self, forKey: .battery)
        profiles = [Profile(account: account, linked: battery != nil,
                            readAt: try v1.decodeIfPresent(Date.self, forKey: .readAt), battery: battery,
                            dailies: try v1.decodeIfPresent(Dailies.self, forKey: .dailies),
                            weekly: try v1.decodeIfPresent(Weekly.self, forKey: .weekly),
                            endgame: try v1.decodeIfPresent(Endgame.self, forKey: .endgame),
                            pass: nil)]
        selectedUID = account.uid
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encodeIfPresent(selectedUID, forKey: .selectedUID)
        try c.encode(profiles, forKey: .profiles)
        try c.encodeIfPresent(doubleDrops, forKey: .doubleDrops)
        try c.encodeIfPresent(assaultWindow, forKey: .assaultWindow)
        try c.encodeIfPresent(checkIn, forKey: .checkIn)
        try c.encodeIfPresent(readsPausedSince, forKey: .readsPausedSince)
        try c.encodeIfPresent(authenticatedUIDs, forKey: .authenticatedUIDs)
        try c.encodeIfPresent(pausedUIDs, forKey: .pausedUIDs)
    }
}

public struct PublicWidgetFacts: Hashable, Sendable {
    public var doubleDrops: [PublicWidgetSnapshot.DoubleDrop]?
    public var assaultWindow: CatalogEndgame.Window?
    public var checkIn: PublicWidgetSnapshot.CheckInDay?
    public var readsPausedSince: Date?
    var authenticatedUIDs: [GameUID]?
    var pausedUIDs: [GameUID]?

    init(doubleDrops: [PublicWidgetSnapshot.DoubleDrop]?,
         assaultWindow: CatalogEndgame.Window? = nil, checkIn: PublicWidgetSnapshot.CheckInDay?,
         readsPausedSince: Date?, authenticatedUIDs: [GameUID]? = nil, pausedUIDs: [GameUID]? = nil) {
        self.doubleDrops = doubleDrops
        self.assaultWindow = assaultWindow
        self.checkIn = checkIn
        self.readsPausedSince = readsPausedSince
        self.authenticatedUIDs = authenticatedUIDs
        self.pausedUIDs = pausedUIDs
    }

    /// `feed` is nil until the events feed has answered this launch; the store then keeps its previous bonus windows.
    public init(feed: [GameEvent]?, checkIn: PublicWidgetSnapshot.CheckInDay?, gate: HoYoLABReadGate,
                authenticatedUIDs: [GameUID]? = nil, assaultWindow: CatalogEndgame.Window? = nil,
                pausedUIDs: [GameUID]? = nil) {
        doubleDrops = feed.map { events in
            events.compactMap { event in
                guard case .doubleDrop(let kind) = event.kind else { return nil }
                return PublicWidgetSnapshot.DoubleDrop(kind: kind, window: event.window)
            }
        }
        self.assaultWindow = assaultWindow
        self.checkIn = checkIn
        self.authenticatedUIDs = authenticatedUIDs
        self.pausedUIDs = pausedUIDs
        readsPausedSince = if case .paused(_, let since) = gate { since } else { nil }
    }

    func keepingFeed(of previous: PublicWidgetFacts) -> PublicWidgetFacts {
        var kept = self
        if doubleDrops == nil {
            kept.doubleDrops = previous.doubleDrops
        }
        if assaultWindow == nil {
            kept.assaultWindow = previous.assaultWindow
        }
        return kept
    }

    static let none = PublicWidgetFacts(doubleDrops: nil, assaultWindow: nil, checkIn: nil,
                                        readsPausedSince: nil)
}
