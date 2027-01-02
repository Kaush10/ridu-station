import Foundation

public enum PublicArchiveError: Error, Hashable, Sendable {
    case unknownProfile(GameUID)
    case profileLinkedToAnotherAccount(GameUID)
    case unknownSnapshot(AgentID)
    case huntClearsOutOfRange(Int)
    case pullAccountChanged
    case pullFileConflict
    case pullPityReviewChanged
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
    public private(set) var membership = InterKnotMembershipHistory()

    private struct EngagementCheckpoint: Codable, Hashable, Sendable {
        let day: GameDay
        let value: Int

        static func latest(_ first: Self, _ second: Self) -> Self {
            (first.day, first.value) >= (second.day, second.value) ? first : second
        }
    }

    private var engagementCheckpoints: [GameUID: EngagementCheckpoint] = [:]

    public static let empty = PublicArchive()

    public init() {}

    public var isEmpty: Bool {
        profiles.all.isEmpty && self == Self.empty
    }

    public mutating func recordScan(_ scan: EndgameScanRecord, for uid: GameUID) {
        var history = scanHistory ?? EndgameScanHistory()
        history.record(scan, for: uid)
        scanHistory = history
    }

    /// `now` is the phone's clock. Here and in every other record that takes it, a kept read stamped after it loses to
    /// the one being recorded.
    public mutating func recordToday(_ snapshot: TodaySnapshot, now: Date = .distantFuture) throws(PublicArchiveError) {
        let profile = try profile(snapshot.uid)
        today.record(snapshot, now: now)
        activity.record(snapshot, clock: profile.clock)
        membership.record(snapshot, clock: profile.clock)
    }

    /// A nil projection leaves the Today deck in Battery mode.
    public func interKnotPassProjection(for uid: GameUID, at now: Date) -> InterKnotPassProjection? {
        guard let profile = profiles[uid], let snapshot = today[uid] else { return nil }
        return membership.projection(for: snapshot, clock: profile.clock, at: now)
    }

    public func engagementLastPresented(for uid: GameUID, at now: Date) -> Int {
        guard let profile = profiles[uid], let checkpoint = engagementCheckpoints[uid],
              checkpoint.day == profile.clock.day(containing: now) else { return 0 }
        return checkpoint.value
    }

    /// Call when playback starts. Later playback and archive imports cannot rewind the day's value.
    public mutating func recordEngagementPresented(_ value: Int, for uid: GameUID,
                                                   at now: Date) throws(PublicArchiveError) {
        let day = try profile(uid).clock.day(containing: now)
        guard value > 0 else { return }
        if let kept = engagementCheckpoints[uid], kept.day == day, kept.value >= value { return }
        engagementCheckpoints[uid] = EngagementCheckpoint(day: day, value: value)
    }

    public mutating func setNotoriousHuntClears(_ clears: Int, for uid: GameUID, at now: Date) throws(PublicArchiveError) {
        try claims.setNotoriousHuntClears(clears, for: uid, at: now, clock: profile(uid).clock)
    }

    public func notoriousHunt(of uid: GameUID, at now: Date) throws(PublicArchiveError) -> NotoriousHuntWeek {
        claims.notoriousHunt(of: uid, at: now, clock: try profile(uid).clock)
    }

    /// Keeps each read build and, when an agent's graded build now wears something else, a snapshot of it.
    public mutating func recordBuilds(_ builds: [AgentBuild], for uid: GameUID, readAt: Date,
                                      now: Date = .distantFuture, profiles: AgentBuildProfiles? = nil,
                                      catalog: PublicCatalog = .bundled) {
        guard !builds.isEmpty else { return }
        roster.recordBuilds(builds, for: uid, readAt: readAt, now: now)
        let current = roster[uid]

        var uniqueIDs: [AgentID] = []
        uniqueIDs.reserveCapacity(builds.count)
        var seen = Set<AgentID>(minimumCapacity: builds.count)
        var prevID = AgentID(Int.min)
        var sorted = true
        for build in builds {
            let id = build.agentID
            if seen.insert(id).inserted {
                if id < prevID { sorted = false }
                prevID = id
                uniqueIDs.append(id)
            }
        }
        if !sorted { uniqueIDs.sort() }

        let uidTracks = self.builds.rawTracks[uid]
        var resolvedProfiles: AgentBuildProfiles?
        var summaryByID: [AgentID: HoYoLABAgentSummary]?
        var pending: [BuildSnapshot] = []
        for agent in uniqueIDs {
            guard let build = current.build(of: agent)?.value else { continue }
            if let list = uidTracks?[agent]?.snapshots {
                var latestBuild: AgentBuild?
                for snap in list.reversed() where snap.takenAt <= now {
                    latestBuild = snap.build
                    break
                }
                if let latestBuild, latestBuild.wears(sameLoadoutAs: build) { continue }
            }
            let activeProfiles = resolvedProfiles ?? {
                let p = profiles ?? catalog.buildProfiles
                resolvedProfiles = p
                return p
            }()
            let summaries: [AgentID: HoYoLABAgentSummary]
            if let existing = summaryByID {
                summaries = existing
            } else if let list = current.agents?.value {
                var map: [AgentID: HoYoLABAgentSummary] = [:]
                map.reserveCapacity(list.count)
                for s in list where map[s.id] == nil { map[s.id] = s }
                summaryByID = map
                summaries = map
            } else {
                summaryByID = [:]
                summaries = [:]
            }
            let summary = summaries[agent]
            let entry = catalog.agent(agent)
            let profile = activeProfiles.profile(for: agent, specialty: summary?.specialty ?? entry?.specialty,
                                                 attribute: summary?.attribute ?? entry?.attribute)
            if pending.isEmpty { pending.reserveCapacity(uniqueIDs.count) }
            pending.append(BuildSnapshot(build: build, grade: DiscGradingEngine.grade(build, profile: profile),
                                         takenAt: readAt))
        }
        if !pending.isEmpty {
            self.builds.recordBatch(pending, for: uid)
        }
    }

    public mutating func recordShowcase(_ showcase: EnkaShowcase, for uid: GameUID, readAt: Date,
                                        now: Date = .distantFuture, catalog: PublicCatalog = .bundled) {
        roster.recordShowcase(showcase, for: uid, readAt: readAt, now: now)
        recordBuilds(showcase.builds, for: uid, readAt: readAt, now: now, catalog: catalog)
    }

    public mutating func recordHoYoLABBuildsRead(for uid: GameUID, at readAt: Date, now: Date = .distantFuture) {
        roster.recordBuildsRead(for: uid, at: readAt, now: now)
    }

    /// Moves guest plans and Event claims into the selected profile without overwriting its own. The app reads the
    /// guest scratchpad only while no profile is selected, so work left there afterwards would be out of reach.
    mutating func absorbGuestScratchpad() {
        guard let uid = profiles.selectedUID else { return }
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
        merged.membership = membership.merging(other.membership)
        merged.engagementCheckpoints = engagementCheckpoints.merging(other.engagementCheckpoints,
                                                                     uniquingKeysWith: EngagementCheckpoint.latest)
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
        case membership, engagementCheckpoints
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
        activity = try c.decodeIfPresent(PlayActivityMatrix.self, forKey: .activity) ?? PlayActivityMatrix()
        endgame = try c.decode(EndgameArchive.self, forKey: .endgame)
        builds = try c.decode(BuildSnapshotHistory.self, forKey: .builds)
        pulls = try c.decode(PullHistoryStore.self, forKey: .pulls)
        plans = try c.decode(PullPlanStore.self, forKey: .plans)
        claims = try c.decode(EventClaimStore.self, forKey: .claims)
        roster = try c.decodeIfPresent(RosterArchive.self, forKey: .roster) ?? RosterArchive()
        scanHistory = try? c.decodeIfPresent(EndgameScanHistory.self, forKey: .scanHistory)
        membership = try c.decodeIfPresent(InterKnotMembershipHistory.self, forKey: .membership) ?? .init()
        engagementCheckpoints = try c.decodeIfPresent([GameUID: EngagementCheckpoint].self,
                                                       forKey: .engagementCheckpoints) ?? [:]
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
        try c.encode(membership, forKey: .membership)
        try c.encode(engagementCheckpoints, forKey: .engagementCheckpoints)
    }
}
