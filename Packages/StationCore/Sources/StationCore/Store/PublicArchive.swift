import Foundation

public enum PublicArchiveError: Error, Hashable, Sendable {
    case unknownProfile(GameUID)
    case unknownSnapshot(AgentID)
    case huntClearsOutOfRange(Int)
}

public struct PublicArchive: Hashable, Sendable {
    public static let schemaVersion = 1

    public var profiles = PublicProfiles()
    public var today = TodayCache()
    public var activity = PlayActivityMatrix()
    public var endgame = EndgameArchive()
    public var builds = BuildSnapshotHistory()
    public var pulls = PullHistoryStore()
    public var plans = PullPlanStore()
    public var claims = EventClaimStore()
    public var roster = RosterArchive()
    public private(set) var scanHistory: EndgameScanHistory?

    public init() {}

    public mutating func recordScan(_ scan: EndgameScanRecord, for uid: GameUID) {
        var history = scanHistory ?? EndgameScanHistory()
        history.record(scan, for: uid)
        scanHistory = history
    }

    public mutating func recordToday(_ snapshot: TodaySnapshot) throws(PublicArchiveError) {
        let profile = try profile(snapshot.uid)
        today.record(snapshot)
        activity.record(snapshot, clock: profile.clock)
    }

    public mutating func setNotoriousHuntClears(_ clears: Int, for uid: GameUID, at now: Date) throws(PublicArchiveError) {
        try claims.setNotoriousHuntClears(clears, for: uid, at: now, clock: profile(uid).clock)
    }

    public func notoriousHunt(of uid: GameUID, at now: Date) throws(PublicArchiveError) -> NotoriousHuntWeek {
        claims.notoriousHunt(of: uid, at: now, clock: try profile(uid).clock)
    }

    /// Keeps each read build and, when an agent's graded build now wears something else, a snapshot of it.
    public mutating func recordBuilds(_ builds: [AgentBuild], for uid: GameUID, readAt: Date,
                                      profiles: AgentBuildProfiles = .standard) {
        for build in builds {
            roster.recordBuild(build, for: uid, readAt: readAt)
        }
        let current = roster[uid]
        for agent in Set(builds.map(\.agentID)).sorted() {
            guard let build = current.build(of: agent)?.value else { continue }
            if let latest = self.builds.snapshots(of: agent, for: uid).last?.build, latest.wears(sameLoadoutAs: build) {
                continue
            }
            let summary = current.agents?.value.first { $0.id == agent }
            let catalog = PublicCatalog.bundled.agent(agent)
            let profile = profiles.profile(for: agent, specialty: summary?.specialty ?? catalog?.specialty,
                                           attribute: summary?.attribute ?? catalog?.attribute)
            self.builds.record(BuildSnapshot(build: build, grade: DiscGradingEngine.grade(build, profile: profile),
                                             takenAt: readAt), for: uid)
        }
    }

    public mutating func recordShowcase(_ showcase: EnkaShowcase, for uid: GameUID, readAt: Date) {
        roster.recordShowcase(showcase, for: uid, readAt: readAt)
        recordBuilds(showcase.builds, for: uid, readAt: readAt)
    }

    public mutating func recordHoYoLABBuildsRead(for uid: GameUID, at readAt: Date) {
        roster.recordBuildsRead(for: uid, at: readAt)
    }

    /// Moves local guest Pulls planner and Event claims into `uid` without overwriting existing UID data.
    public mutating func absorbGuestScratchpad(into uid: GameUID) {
        plans.absorbGuest(into: uid)
        claims.absorbGuest(into: uid)
    }

    public func merging(_ other: PublicArchive) -> PublicArchive {
        var merged = PublicArchive()
        merged.profiles = profiles.merging(other.profiles)
        merged.today = today.merging(other.today)
        merged.activity = activity.merging(other.activity)
        merged.endgame = endgame.merging(other.endgame)
        merged.builds = builds.merging(other.builds)
        merged.pulls = pulls.merging(other.pulls)
        merged.plans = plans.merging(other.plans)
        merged.claims = claims.merging(other.claims)
        merged.roster = roster.merging(other.roster)
        merged.scanHistory = other.scanHistory.map { (scanHistory ?? EndgameScanHistory()).merging($0) } ?? scanHistory
        return merged
    }

    private func profile(_ uid: GameUID) throws(PublicArchiveError) -> PublicProfile {
        guard let profile = profiles[uid] else { throw .unknownProfile(uid) }
        return profile
    }
}

extension PublicArchive: Codable {
    private enum CodingKeys: String, CodingKey {
        case schemaVersion, profiles, today, activity, endgame, builds, pulls, plans, claims, roster, scanHistory
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let version = try c.decode(Int.self, forKey: .schemaVersion)
        guard version == Self.schemaVersion else {
            throw DecodingError.dataCorruptedError(forKey: .schemaVersion, in: c,
                                                   debugDescription: "History schema \(version) is not \(Self.schemaVersion)")
        }
        profiles = try c.decode(PublicProfiles.self, forKey: .profiles)
        today = try c.decode(TodayCache.self, forKey: .today)
        activity = c.contains(.activity) ? try c.decode(PlayActivityMatrix.self, forKey: .activity) : PlayActivityMatrix()
        endgame = try c.decode(EndgameArchive.self, forKey: .endgame)
        builds = try c.decode(BuildSnapshotHistory.self, forKey: .builds)
        pulls = try c.decode(PullHistoryStore.self, forKey: .pulls)
        plans = try c.decode(PullPlanStore.self, forKey: .plans)
        claims = try c.decode(EventClaimStore.self, forKey: .claims)
        roster = try c.decodeIfPresent(RosterArchive.self, forKey: .roster) ?? RosterArchive()
        scanHistory = try? c.decodeIfPresent(EndgameScanHistory.self, forKey: .scanHistory)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(Self.schemaVersion, forKey: .schemaVersion)
        try c.encode(profiles, forKey: .profiles)
        try c.encode(today, forKey: .today)
        try c.encode(activity, forKey: .activity)
        try c.encode(endgame, forKey: .endgame)
        try c.encode(builds, forKey: .builds)
        try c.encode(pulls, forKey: .pulls)
        try c.encode(plans, forKey: .plans)
        try c.encode(claims, forKey: .claims)
        try c.encode(roster, forKey: .roster)
        try c.encodeIfPresent(scanHistory, forKey: .scanHistory)
    }
}
