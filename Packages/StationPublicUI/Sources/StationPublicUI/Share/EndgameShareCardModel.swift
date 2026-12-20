import Foundation
import StationCore

/// Everything an endgame card prints, already worded. Built from an `EndgameShareCard`; drawing only places it.
nonisolated struct EndgameShareCardModel: Hashable, Sendable {
    struct Face: Hashable, Sendable {
        let name: String
        let art: URL?
        let rarity: Rarity?
    }

    struct Team: Hashable, Sendable {
        let agents: [Face]
        let bangboo: Face?
    }

    struct Stage: Hashable, Sendable {
        /// The boss name over one or two lines.
        let title: [String]
        let art: URL?
        /// Where the art sits in its frame when it is taller than the frame, 0 at the top.
        let artAnchor: CGFloat
        let buff: String?
        let buffArt: URL?
        let team: Team?
        let stars: Int
        let score: Int
    }

    struct Side: Hashable, Sendable {
        let team: Team
        let seconds: Int?
    }

    struct Node: Hashable, Sendable {
        let number: Int
        let isCleared: Bool
        let rating: ShiyuCycle.Rating?
        let sides: [Side]

        /// The sides' times together; nil while any of them is unread.
        var seconds: Int? {
            let times = sides.compactMap(\.seconds)
            return times.isEmpty || times.count != sides.count ? nil : times.reduce(0, +)
        }
    }

    struct Assault: Hashable, Sendable {
        let score: Int
        let stars: Int
        let maxStars: Int
        /// The share of players this score sits in, such as "1.6%".
        let top: String?
        let stages: [Stage]
    }

    struct Shiyu: Hashable, Sendable {
        let rating: ShiyuCycle.Rating?
        let cleared: Int
        let seconds: Int?
        let nodes: [Node]

        var bestSeconds: Int? { nodes.compactMap(\.seconds).min() }
    }

    enum Result: Hashable, Sendable {
        case assault(Assault)
        case shiyu(Shiyu)
    }

    let owner: ShareCardOwner
    let dates: String
    let result: Result

    var title: String {
        switch result {
        case .assault: "Deadly Assault"
        case .shiyu: "Shiyu Defense"
        }
    }

    var footer: String {
        switch result {
        case .assault(let assault):
            let cleared = assault.stages.count { $0.stars > 0 }
            return "Deadly Assault    /    \(cleared) \(cleared == 1 ? "stage" : "stages") cleared"
        case .shiyu:
            return "Shiyu Defense    /    Critical Node"
        }
    }

    /// The result in a few words, for VoiceOver.
    var summary: String {
        switch result {
        case .assault(let assault): "score \(assault.score), \(assault.stars) of \(assault.maxStars) stars"
        case .shiyu(let shiyu):
            "\(shiyu.cleared) of \(shiyu.nodes.count) cleared" + (shiyu.rating.map { ", rating \($0.rawValue)" } ?? "")
        }
    }

    /// Splits a boss name where its longer line is shortest: "Corrupted" over "Overlord Pompey".
    static func lines(of name: String) -> [String] {
        let words = name.split(separator: " ").map(String.init)
        guard words.count > 1 else { return [name] }
        return (1..<words.count)
            .map { [words[..<$0].joined(separator: " "), words[$0...].joined(separator: " ")] }
            .min { max($0[0].count, $0[1].count) < max($1[0].count, $1[1].count) } ?? [name]
    }
}

extension EndgameShareCardModel {
    static let stageLimit = 3

    /// Nil when the cycle the card is for hasn't been read.
    init?(_ card: EndgameShareCard, in inputs: PublicInputs) {
        owner = ShareCardOwner(nickname: card.nickname, level: card.level, uid: card.uid, region: card.region)
        dates = EndgameFormat(region: card.region).cardRange(card.opens, card.closes)
        let lineups = EndgameLineups(inputs)
        switch card.ref.mode {
        case .assault:
            guard let cycle = card.assault else { return nil }
            result = .assault(Assault(
                score: cycle.score, stars: cycle.stars, maxStars: AssaultCycle.maxStars,
                top: cycle.topRankBasisPoints.map(EndgameFormat.topPercent),
                stages: zip(cycle.runs, card.bosses).prefix(Self.stageLimit).map { run, boss in
                    Stage(title: Self.lines(of: run.boss), art: boss.art, artAnchor: 0.15, buff: run.buffs.first?.name,
                          buffArt: run.buffs.first?.icon, team: run.team.map { Self.team($0, lineups) },
                          stars: run.stars, score: run.score)
                }
            ))
        case .shiyu:
            guard let cycle = card.shiyu else { return nil }
            result = .shiyu(Self.shiyu(cycle, lineups))
        }
    }

    /// HoYoLAB sends teams and times only for some frontiers, so every node gets a row and the unread ones say so.
    private static func shiyu(_ cycle: ShiyuCycle, _ lineups: EndgameLineups) -> Shiyu {
        let cleared: Int
        let rating: ShiyuCycle.Rating?
        switch cycle.outcome {
        case .notAttempted: (cleared, rating) = (0, nil)
        case .reached(let frontier): (cleared, rating) = (frontier, nil)
        case .cleared(let overall, let frontier, _): (cleared, rating) = (frontier, overall)
        }
        let nodes = (1...ShiyuCycle.frontierCount).map { number in
            let isLast = number == ShiyuCycle.frontierCount
            let frontier = isLast ? cycle.critical : cycle.frontiers.first { $0.number == number && !$0.isCritical }
            return Node(number: number, isCleared: number <= cleared, rating: frontier?.rating,
                        sides: (frontier?.nodes ?? []).prefix(2).map {
                            Side(team: team($0.team, lineups), seconds: $0.clearSeconds)
                        })
        }
        return Shiyu(rating: rating, cleared: cleared, seconds: cycle.clearSeconds, nodes: nodes)
    }

    private static func team(_ team: EndgameTeam, _ lineups: EndgameLineups) -> Team {
        let lineup = lineups.lineup(team)
        return Team(agents: lineup.agents.prefix(3).map(face), bangboo: lineup.bangboo.map(face))
    }

    private static func face(_ face: EndgameFace) -> Face {
        Face(name: face.name, art: face.art, rarity: face.rarity)
    }
}

private extension EndgameFormat {
    /// "NOV 21   —   DEC 05".
    func cardRange(_ opens: Date, _ closes: Date) -> String {
        let last = closes.addingTimeInterval(-1)
        return "\(monthCaps(opens)) \(paddedDay(opens))   —   \(monthCaps(last)) \(paddedDay(last))"
    }

    private func paddedDay(_ date: Date) -> String {
        let day = dayCaps(date).day
        return day.count < 2 ? "0" + day : day
    }
}
