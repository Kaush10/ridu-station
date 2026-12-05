import Foundation
import StationCore

nonisolated public struct PublicLiveActivity: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Hashable, Sendable {
        case battery, endgame, doubleDrop
    }

    public struct Battery: Codable, Hashable, Sendable {
        public let max: Int
        public let fullAt: Date
        public let value: Int
        public let valueAt: Date
        public let isEstimate: Bool

        public var emptyAt: Date { fullAt.addingTimeInterval(-Double(max * BatteryReading.secondsPerCharge)) }
    }

    public struct Endgame: Codable, Hashable, Sendable {
        public enum Mode: String, Codable, Hashable, Sendable {
            case deadlyAssault, shiyuDefense
        }

        public let mode: Mode
        public let closes: Date
        public let stars: Int?
        public let maxStars: Int
        public let rating: String?
        public let otherCloses: Date?
    }

    public struct DoubleDrop: Codable, Hashable, Sendable {
        public let kind: EventKind.DoubleDrop
        public let starts: Date
        public let ends: Date
        public let days: Int
        public let elapsedDays: Int
    }

    public enum Content: Codable, Hashable, Sendable {
        case battery(Battery)
        case endgame(Endgame)
        case doubleDrop(DoubleDrop)

        public var kind: Kind {
            switch self {
            case .battery: .battery
            case .endgame: .endgame
            case .doubleDrop: .doubleDrop
            }
        }

        public var staleDate: Date? {
            switch self {
            case .battery(let battery): battery.fullAt
            case .endgame(let endgame): endgame.closes
            case .doubleDrop(let drop): drop.ends
            }
        }
    }

    public struct ContentState: Codable, Hashable, Sendable {
        public let episode: Episode
        public let content: Content

        public init(episode: Episode, content: Content) {
            self.episode = episode
            self.content = content
        }
    }

    public struct Episode: Codable, Hashable, Sendable {
        public static let batteryDrift: TimeInterval = 30 * 60

        public let kind: Kind
        public let subject: String
        public let anchor: Date

        public func isSameRun(as other: Episode) -> Bool {
            guard kind == other.kind, subject == other.subject else { return false }
            return kind == .battery ? abs(anchor.timeIntervalSince(other.anchor)) <= Self.batteryDrift : anchor == other.anchor
        }
    }

    public let kind: Kind

    public init(kind: Kind) {
        self.kind = kind
    }
}

/// What is due on the Lock Screen at a moment, best first.
nonisolated public enum PublicLiveActivityPlan {
    public static let batteryLead: TimeInterval = 4 * 3600
    public static let endgameLead: TimeInterval = 24 * 3600

    public static func due(_ snapshot: PublicWidgetSnapshot, at now: Date,
                           fallbackRegion: ServerRegion? = nil) -> [PublicLiveActivity.ContentState] {
        let profile = snapshot.selected
        let region = profile?.account.region ?? fallbackRegion ?? .nearest(to: NSTimeZone.default)
        let source = PublicWidgetSource(snapshot: snapshot, feed: [], endgame: .none, fallbackRegion: region)
        let face = PublicWidgetBoard.face(source, uid: profile?.id, at: now)
        let accountActivities: [PublicLiveActivity.ContentState?] = if let profile, profile.linked {
            [battery(face, profile), endgame(face)]
        } else {
            []
        }
        return (accountActivities + [doubleDrop(face)]).compactMap { $0 }
    }

    static func battery(_ face: PublicWidgetFace, _ profile: PublicWidgetSnapshot.Profile) -> PublicLiveActivity.ContentState? {
        let battery = face.battery
        guard let current = battery.current, let fullAt = battery.fullAt,
              fullAt.timeIntervalSince(face.date) <= batteryLead else { return nil }
        let episode = PublicLiveActivity.Episode(kind: .battery, subject: profile.id.rawValue, anchor: fullAt)
        return .init(episode: episode, content: .battery(.init(max: battery.max, fullAt: fullAt, value: current,
                                                               valueAt: face.date, isEstimate: battery.isEstimate)))
    }

    static func endgame(_ face: PublicWidgetFace) -> PublicLiveActivity.ContentState? {
        let open = [face.endgame.assault, face.endgame.shiyu].compactMap { $0 }
            .filter { !$0.isComplete && $0.closes.timeIntervalSince(face.date) <= endgameLead }
        guard let due = open.min(by: { $0.closes < $1.closes }) else { return nil }
        let other = [face.endgame.assault, face.endgame.shiyu].compactMap { $0 }.first { $0 != due }
        let content: PublicLiveActivity.Endgame = switch due.mode {
        case .deadlyAssault(let stars, let maxStars, _):
            .init(mode: .deadlyAssault, closes: due.closes, stars: stars, maxStars: maxStars, rating: nil,
                  otherCloses: other?.closes)
        case .shiyuDefense(let rating):
            .init(mode: .shiyuDefense, closes: due.closes, stars: nil, maxStars: 0, rating: rating,
                  otherCloses: other?.closes)
        }
        let episode = PublicLiveActivity.Episode(kind: .endgame, subject: content.mode.rawValue, anchor: due.closes)
        return .init(episode: episode, content: .endgame(content))
    }

    static func doubleDrop(_ face: PublicWidgetFace) -> PublicLiveActivity.ContentState? {
        guard let drop = face.doubleDrop else { return nil }
        let episode = PublicLiveActivity.Episode(kind: .doubleDrop, subject: drop.kind.rawValue, anchor: drop.starts)
        return .init(episode: episode, content: .doubleDrop(.init(kind: drop.kind, starts: drop.starts, ends: drop.ends,
                                                                  days: drop.days, elapsedDays: drop.elapsedDays)))
    }
}

/// The driver's one rule:
/// - Off (the Account switch or iOS) ends everything and forgets what was swiped away.
/// - A run the app started that is no longer running was ended outside the app (swiped, or ended by iOS): it stays
///   away for the rest of that run.
/// - Otherwise the best due run shows, updating a running activity of its kind in place, and only one runs.
nonisolated public struct PublicLiveActivitySync: Hashable, Sendable {
    public struct Running: Hashable, Sendable {
        public let id: String
        public let kind: PublicLiveActivity.Kind

        public init(id: String, kind: PublicLiveActivity.Kind) {
            self.id = id
            self.kind = kind
        }
    }

    public struct Memory: Codable, Hashable, Sendable {
        public var started: PublicLiveActivity.Episode?
        public var dismissed: [PublicLiveActivity.Episode]

        public init(started: PublicLiveActivity.Episode? = nil, dismissed: [PublicLiveActivity.Episode] = []) {
            self.started = started
            self.dismissed = dismissed
        }
    }

    public enum Step: Hashable, Sendable {
        case start(PublicLiveActivity.ContentState)
        case update(id: String, PublicLiveActivity.ContentState)
        case end(id: String)
    }

    public let steps: [Step]
    public let memory: Memory

    public static func decide(due: [PublicLiveActivity.ContentState], running: [Running], memory: Memory,
                              isOn: Bool) -> PublicLiveActivitySync {
        guard isOn else {
            return .init(steps: running.map { .end(id: $0.id) }, memory: Memory())
        }
        var dismissed = memory.dismissed
        if let started = memory.started, !running.contains(where: { $0.kind == started.kind }) {
            dismissed.append(started)
        }
        dismissed = dismissed.filter { gone in due.contains { $0.episode.isSameRun(as: gone) } }
        guard let wish = due.first(where: { state in !dismissed.contains { state.episode.isSameRun(as: $0) } }) else {
            return .init(steps: running.map { .end(id: $0.id) }, memory: Memory(dismissed: dismissed))
        }
        let keep = running.first { $0.kind == wish.content.kind }
        var steps: [Step] = running.filter { $0 != keep }.map { .end(id: $0.id) }
        steps.append(keep.map { .update(id: $0.id, wish) } ?? .start(wish))
        return .init(steps: steps, memory: Memory(started: wish.episode, dismissed: dismissed))
    }
}
