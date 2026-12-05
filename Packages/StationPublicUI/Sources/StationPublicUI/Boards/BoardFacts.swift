import Foundation
import StationCore

let urgentWindow: TimeInterval = 24 * 3600

public struct PublicEventRow: Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let kind: EventKind
    public let starts: Date
    public let ends: Date
    public let rewards: [String]
    public let summary: String
    public let cover: URL?
    public let isClaimed: Bool
    public let isUrgent: Bool

    public var leadReward: String? { rewards.first }

    public var isClaimable: Bool {
        if case .doubleDrop = kind { false } else { true }
    }
}

public struct PublicReward: Hashable, Sendable {
    public let name: String
    public let count: Int?

    init(_ text: String) {
        let parts = text.components(separatedBy: " ×")
        if parts.count == 2, let count = Int(parts[1].replacingOccurrences(of: ",", with: "")) {
            name = parts[0]
            self.count = count
        } else {
            name = text
            count = nil
        }
    }

    var polychromes: Int { name == "Polychrome" ? count ?? 0 : 0 }
}

public struct PublicEndgameDeadline: Hashable, Sendable {
    public enum Mode: Hashable, Sendable {
        case deadlyAssault(stars: Int, score: Int)
        case shiyuDefense(ShiyuCycle.Outcome)
    }

    public let mode: Mode
    public let opens: Date
    public let closes: Date
    public let isComplete: Bool
}

extension PublicInputs {
    var claimedIDs: Set<String> { uid.map { archive.claims.claimedEventIDs(of: $0) } ?? [] }

    var feedEvents: [GameEvent] { events?.content.events ?? [] }

    func row(_ event: GameEvent) -> PublicEventRow {
        let window = event.window.interval(on: region)
        let claimed = claimedIDs.contains(event.id)
        return PublicEventRow(id: event.id, name: event.name, kind: event.kind, starts: window.start, ends: window.end,
                              rewards: event.rewards, summary: event.summary, cover: event.cover, isClaimed: claimed,
                              isUrgent: !claimed && window.end.timeIntervalSince(now) <= urgentWindow)
    }

    var activeClaimable: [PublicEventRow] {
        feedEvents.filter { !$0.isDoubleDrop && $0.window.status(at: now, on: region) == .active }.map(row)
    }

    var activeDoubleDrops: [GameEvent] {
        feedEvents.filter { $0.isDoubleDrop && $0.window.status(at: now, on: region) == .active }
    }

    func event(matching query: String) -> GameEvent? {
        feedEvents.first { $0.id == query } ?? feedEvents.first { $0.name.caseInsensitiveCompare(query) == .orderedSame }
    }

    var newCodes: [RedemptionCodeEntry] {
        let settled = uid.map { archive.claims.settledCodes(of: $0) } ?? []
        return catalog.redeemableCodes(on: region, at: now)
            .filter { entry in CodeRedemption.Code(rawValue: entry.code).map { !settled.contains($0) } ?? false }
            .sorted { ($0.expires ?? .distantFuture, $0.code) < ($1.expires ?? .distantFuture, $1.code) }
    }

    var openEndgame: [PublicEndgameDeadline] {
        guard let uid else { return [] }
        let assault = archive.endgame.assaultCycles(of: uid).map(\.cycle)
            .filter { $0.opens <= now && now < $0.closes }
            .map { PublicEndgameDeadline(mode: .deadlyAssault(stars: $0.stars, score: $0.score), opens: $0.opens,
                                         closes: $0.closes, isComplete: $0.stars >= AssaultCycle.maxStars) }
        let shiyu = archive.endgame.shiyuCycles(of: uid).map(\.cycle)
            .filter { $0.opens <= now && now < $0.closes }
            .map { cycle in
                PublicEndgameDeadline(mode: .shiyuDefense(cycle.outcome), opens: cycle.opens, closes: cycle.closes,
                                      isComplete: cycle.outcome.rating == .sPlus)
            }
        return (assault + shiyu).sorted { $0.closes < $1.closes }
    }

    var endgameClosingSoon: [PublicEndgameDeadline] {
        openEndgame.filter { !$0.isComplete && $0.closes.timeIntervalSince(now) <= urgentWindow }
    }
}

extension GameEvent {
    var isDoubleDrop: Bool {
        if case .doubleDrop = kind { true } else { false }
    }
}

extension ShiyuCycle.Outcome {
    var rating: ShiyuCycle.Rating? {
        if case .cleared(let rating, _, _) = self { rating } else { nil }
    }
}
