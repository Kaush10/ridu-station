import Foundation

public struct BuildSnapshotHistory: Hashable, Codable, Sendable {
    public enum Baseline: Hashable, Sendable {
        case pinned(BuildSnapshot)
        case oldest(BuildSnapshot)

        public var snapshot: BuildSnapshot {
            switch self {
            case .pinned(let snapshot), .oldest(let snapshot): snapshot
            }
        }
    }

    struct Pin: Hashable, Codable, Sendable {
        let takenAt: Date
        let contentHash: String

        init(_ snapshot: BuildSnapshot) {
            takenAt = snapshot.takenAt
            contentHash = snapshot.contentHash
        }

        init(takenAt: Date, contentHash: String) {
            self.takenAt = takenAt
            self.contentHash = contentHash
        }

        func matches(_ snapshot: BuildSnapshot) -> Bool {
            snapshot.takenAt == takenAt && snapshot.contentHash == contentHash
        }
    }

    struct Track: Hashable, Codable, Sendable {
        private(set) var snapshots: [BuildSnapshot] = []
        private(set) var pin: Pin?

        init() {}

        init(snapshots: [BuildSnapshot], pin: Pin?) {
            self.snapshots = snapshots
            self.pin = pin
        }

        var latest: BuildSnapshot? { snapshots.last }

        var baseline: Baseline? {
            if let pinned = pin.flatMap({ pin in snapshots.first(where: pin.matches) }) { return .pinned(pinned) }
            return snapshots.first.map(Baseline.oldest)
        }

        mutating func record(_ snapshot: BuildSnapshot) -> Bool {
            if let latest, latest.takenAt < snapshot.takenAt {
                guard latest.contentHash != snapshot.contentHash else { return false }
                snapshots.append(snapshot)
                return true
            }
            let before = snapshots
            snapshots.append(snapshot)
            normalize(for: snapshot.agentID)
            return snapshots != before
        }

        mutating func pin(_ snapshot: BuildSnapshot) -> Bool {
            guard snapshots.contains(where: Pin(snapshot).matches) else { return false }
            pin = Pin(snapshot)
            return true
        }

        mutating func unpin() {
            pin = nil
        }

        func merging(_ other: Track, for agent: AgentID) -> Track {
            var merged = self
            merged.snapshots += other.snapshots
            merged.pin = pin ?? other.pin
            merged.normalize(for: agent)
            return merged
        }

        mutating func normalize(for agent: AgentID) {
            snapshots.removeAll { $0.agentID != agent || ($0.build?.agentID ?? agent) != agent }
            if let pin, !snapshots.contains(where: pin.matches) { self.pin = nil }
            snapshots.sort { ($0.takenAt, $0.contentHash) < ($1.takenAt, $1.contentHash) }
            // Collapse consecutive reads only. A switch back to a former build is a real change.
            var changes: [BuildSnapshot] = []
            for snapshot in snapshots {
                if let last = changes.last, last.contentHash == snapshot.contentHash {
                    guard last.takenAt != snapshot.takenAt, pin?.matches(snapshot) == true else { continue }
                    changes.removeLast()
                }
                changes.append(snapshot)
            }
            snapshots = changes
        }
    }

    private final class Storage: Sendable {
        let tracks: [GameUID: [AgentID: Track]]
        init(_ tracks: [GameUID: [AgentID: Track]]) { self.tracks = tracks }
    }

    private static let emptyStorage = Storage([:])
    private var storage: Storage
    private var tracks: [GameUID: [AgentID: Track]] { storage.tracks }

    var rawTracks: [GameUID: [AgentID: Track]] { storage.tracks }

    var totalSnapshotCount: Int {
        var total = 0
        for agents in storage.tracks.values {
            for track in agents.values {
                total &+= track.snapshots.count
            }
        }
        return total
    }

    mutating func clearTracksForSkeleton() {
        storage = Self.emptyStorage
    }

    mutating func setDecodedTracks(_ decoded: [GameUID: [AgentID: Track]]) {
        storage = decoded.isEmpty ? Self.emptyStorage : Storage(decoded)
    }

    public init() {
        storage = Self.emptyStorage
    }

    public static func == (lhs: BuildSnapshotHistory, rhs: BuildSnapshotHistory) -> Bool {
        lhs.storage === rhs.storage || lhs.storage.tracks == rhs.storage.tracks
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(storage.tracks)
    }

    private enum CodingKeys: String, CodingKey { case tracks }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decoded = try c.decode([GameUID: [AgentID: Track]].self, forKey: .tracks)
        let normalized: [GameUID: [AgentID: Track]] = try decoded.compactMapValues { agents in
            var valid: [AgentID: Track] = [:]
            for (agent, stored) in agents {
                var track = stored
                if let pin = track.pin, !track.snapshots.contains(where: pin.matches) {
                    throw DecodingError.dataCorruptedError(forKey: .tracks, in: c, debugDescription: "Pin without snapshot")
                }
                track.normalize(for: agent)
                if !track.snapshots.isEmpty { valid[agent] = track }
            }
            return valid.isEmpty ? nil : valid
        }
        storage = normalized.isEmpty ? Self.emptyStorage : Storage(normalized)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(tracks, forKey: .tracks)
    }

    @discardableResult
    public mutating func record(_ snapshot: BuildSnapshot, for uid: GameUID) -> Bool {
        var next = tracks
        let recorded = next[uid, default: [:]][snapshot.agentID, default: Track()].record(snapshot)
        if recorded { storage = Storage(next) }
        return recorded
    }

    mutating func recordBatch(_ snapshots: [BuildSnapshot], for uid: GameUID) {
        guard !snapshots.isEmpty else { return }
        var next = tracks
        var uidTracks = next[uid] ?? [:]
        uidTracks.reserveCapacity(uidTracks.count &+ snapshots.count)
        var changed = false
        for snapshot in snapshots {
            if uidTracks[snapshot.agentID, default: Track()].record(snapshot) {
                changed = true
            }
        }
        if changed {
            next[uid] = uidTracks
            storage = Storage(next)
        }
    }

    public func snapshots(of agent: AgentID, for uid: GameUID) -> [BuildSnapshot] {
        tracks[uid]?[agent]?.snapshots ?? []
    }

    public func agents(for uid: GameUID) -> [AgentID] {
        (tracks[uid] ?? [:]).filter { !$0.value.snapshots.isEmpty }.keys.sorted()
    }

    public mutating func pinBaseline(_ snapshot: BuildSnapshot, for uid: GameUID) throws(PublicArchiveError) {
        var next = tracks
        guard next[uid]?[snapshot.agentID]?.pin(snapshot) == true else {
            throw .unknownSnapshot(snapshot.agentID)
        }
        storage = Storage(next)
    }

    public mutating func unpinBaseline(of agent: AgentID, for uid: GameUID) {
        guard tracks[uid]?[agent]?.pin != nil else { return }
        var next = tracks
        next[uid]?[agent]?.unpin()
        storage = Storage(next)
    }

    public func baseline(of agent: AgentID, for uid: GameUID) -> Baseline? {
        tracks[uid]?[agent]?.baseline
    }

    public func diffAgainstBaseline(of agent: AgentID, for uid: GameUID) -> BuildDiff? {
        guard let track = tracks[uid]?[agent], let baseline = track.baseline, let latest = track.latest else {
            return nil
        }
        return BuildDiff(baseline: baseline.snapshot, current: latest)
    }

    func merging(_ other: BuildSnapshotHistory) -> BuildSnapshotHistory {
        guard !other.tracks.isEmpty else { return self }
        var next = tracks
        for (uid, agents) in other.tracks {
            for (agent, track) in agents {
                let local = next[uid]?[agent] ?? Track()
                next[uid, default: [:]][agent] = local.merging(track, for: agent)
            }
        }
        var merged = BuildSnapshotHistory()
        merged.storage = Storage(next)
        return merged
    }
}
