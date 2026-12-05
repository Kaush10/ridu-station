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

        func matches(_ snapshot: BuildSnapshot) -> Bool {
            snapshot.takenAt == takenAt && snapshot.contentHash == contentHash
        }
    }

    struct Track: Hashable, Sendable {
        private(set) var snapshots: [BuildSnapshot]
        private(set) var pin: Pin?

        init() {
            snapshots = []
            pin = nil
        }

        init?(snapshots: [BuildSnapshot], pin: Pin?) {
            let ordered = Self.ordered(snapshots)
            guard pin.map({ pin in ordered.contains(where: pin.matches) }) ?? true else { return nil }
            self.snapshots = ordered
            self.pin = pin
        }

        var latest: BuildSnapshot? { snapshots.last }

        var baseline: Baseline? {
            if let pinned = pin.flatMap({ pin in snapshots.first(where: pin.matches) }) { return .pinned(pinned) }
            return snapshots.first.map(Baseline.oldest)
        }

        mutating func record(_ snapshot: BuildSnapshot) -> Bool {
            guard latest?.contentHash != snapshot.contentHash else { return false }
            let before = snapshots
            snapshots = Self.ordered(snapshots + [snapshot])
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

        func merging(_ other: Track) -> Track {
            var merged = self
            merged.snapshots = Self.ordered(snapshots + other.snapshots)
            merged.pin = pin ?? other.pin
            return merged
        }

        private static func ordered(_ snapshots: [BuildSnapshot]) -> [BuildSnapshot] {
            var seen: Set<Pin> = []
            return snapshots
                .filter { seen.insert(Pin($0)).inserted }
                .sorted { ($0.takenAt, $0.contentHash) < ($1.takenAt, $1.contentHash) }
        }
    }

    private var tracks: [GameUID: [AgentID: Track]]

    public init() {
        tracks = [:]
    }

    @discardableResult
    public mutating func record(_ snapshot: BuildSnapshot, for uid: GameUID) -> Bool {
        tracks[uid, default: [:]][snapshot.agentID, default: Track()].record(snapshot)
    }

    public func snapshots(of agent: AgentID, for uid: GameUID) -> [BuildSnapshot] {
        tracks[uid]?[agent]?.snapshots ?? []
    }

    public func agents(for uid: GameUID) -> [AgentID] {
        (tracks[uid] ?? [:]).filter { !$0.value.snapshots.isEmpty }.keys.sorted()
    }

    public mutating func pinBaseline(_ snapshot: BuildSnapshot, for uid: GameUID) throws(PublicArchiveError) {
        guard tracks[uid]?[snapshot.agentID]?.pin(snapshot) == true else {
            throw .unknownSnapshot(snapshot.agentID)
        }
    }

    public mutating func unpinBaseline(of agent: AgentID, for uid: GameUID) {
        tracks[uid]?[agent]?.unpin()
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
        var merged = self
        for (uid, agents) in other.tracks {
            merged.tracks[uid, default: [:]].merge(agents) { $0.merging($1) }
        }
        return merged
    }
}

extension BuildSnapshotHistory.Track: Codable {
    private enum CodingKeys: String, CodingKey { case snapshots, pin }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let track = Self(snapshots: try c.decode([BuildSnapshot].self, forKey: .snapshots),
                               pin: try c.decodeIfPresent(BuildSnapshotHistory.Pin.self, forKey: .pin))
        else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Pin without snapshot")) }
        self = track
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(snapshots, forKey: .snapshots)
        try c.encodeIfPresent(pin, forKey: .pin)
    }
}
