import Foundation
import StationCore
import StationDesignKit

extension EventsFormat {
    func headStatus(_ board: EventsBoard, now: Date) -> PublicHeadEventsStatus? {
        guard !board.toClaim.isEmpty || !board.claimed.isEmpty || board.version != nil else { return nil }
        let versionTag = board.version.map { "v\($0.number) \($0.daysLeft)D" }
        return PublicHeadEventsStatus(toClaim: board.toClaim.count, claimed: board.claimed.count,
                                      versionTag: versionTag, accessibilitySummary: readout(board, now: now).lowercased())
    }

    func readout(_ board: EventsBoard, now: Date) -> String {
        if let soonest = board.endingSoon.first {
            let left = Self.remaining(soonest.ends.timeIntervalSince(now))
            return "\(board.toClaim.count) TO CLAIM · \(board.endingSoon.count) ENDS \(left.value)\(left.unit.uppercased())"
        }
        var parts: [String] = []
        if let version = board.version { parts += ["v\(version.number)", "\(version.daysLeft)D"] }
        if board.allClaimed {
            parts.append("ALL CLAIMED")
        } else if !board.toClaim.isEmpty {
            parts.append("\(board.toClaim.count) TO CLAIM")
        }
        return parts.isEmpty ? "EVENTS" : parts.joined(separator: " · ")
    }

    static func versionKicker(_ version: EventsBoard.Version) -> String {
        "VERSION \(version.number) · \(version.daysLeft) \(version.daysLeft == 1 ? "DAY" : "DAYS") LEFT"
    }

    static func deadlineTitle(_ deadline: EventsBoard.Deadline) -> String {
        switch deadline.kind {
        case .endgame(let endgame): "\(endgameName(endgame)) \(endgameVerb(endgame))"
        case .weeklyReset: "Weekly reset"
        case .doubleDropEnds(let drop): "\(drop.name) 2× ends"
        case .eventEnds(let event): "\(event.name) ends"
        }
    }

    func deadlineWhen(_ date: Date) -> String {
        "\(weekdayDay(date)) · \(time(date))"
    }

    static func endgameName(_ deadline: PublicEndgameDeadline) -> String {
        switch deadline.mode {
        case .deadlyAssault: "Deadly Assault"
        case .shiyuDefense: "Shiyu Defense"
        }
    }

    static func endgameVerb(_ deadline: PublicEndgameDeadline) -> String {
        switch deadline.mode {
        case .deadlyAssault: "closes"
        case .shiyuDefense: "resets"
        }
    }

    func claimDetail(_ row: PublicEventRow) -> (lead: String, ends: String) {
        let ends = row.isUrgent ? "ends \(time(row.ends))" : "ends \(day(row.ends))"
        return (row.leadReward.map { "\($0) · " } ?? "", ends)
    }

    struct ComingLine: Hashable {
        enum Trailing: Hashable {
            case none, doubleDrop, polychromes(Int)
        }

        let eventID: String
        let title: String
        let detail: String
        let trailing: Trailing
    }

    static func coming(_ day: EventsBoard.ComingDay) -> ComingLine? {
        guard let first = day.events.first else { return nil }
        let others = day.events.dropFirst().map(\.name)
        var trailing = ComingLine.Trailing.none
        let detail: String
        switch first.kind {
        case .doubleDrop:
            detail = "Double drops · \(length(DateInterval(start: first.starts, end: max(first.starts, first.ends))))"
            trailing = .doubleDrop
        case .login:
            detail = loginDays(first.summary).map { "Log in \($0) days" } ?? first.rewards.prefix(2).joined(separator: " · ")
            if let total = polychromeTotal(first.rewards) { trailing = .polychromes(total) }
        default:
            detail = first.rewards.prefix(2).joined(separator: " · ")
        }
        return ComingLine(eventID: first.id, title: first.name,
                          detail: others.isEmpty ? detail : "+ \(others.joined(separator: ", "))", trailing: trailing)
    }

    func nextOpens(_ event: PublicEventRow) -> String {
        "Next opens \(weekdayDay(event.starts)) · \(Self.capsuleName(event.name))"
    }

    static func loginDays(_ summary: String) -> Int? {
        let words = summary.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        for (index, word) in words.enumerated() where index + 1 < words.count && words[index + 1].hasPrefix("day") {
            if let days = Int(word) { return days }
        }
        return nil
    }
}
