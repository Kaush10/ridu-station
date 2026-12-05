import Foundation
import StationCore

/// Paper `1HVE-1`.
struct PullsHistoryBoard: Hashable, Sendable {
    struct Stat: Hashable, Sendable {
        let title: String
        let figure: String
        let unit: String?
        let detail: String
        let tone: PullsBoard.Tone
    }

    struct Row: Hashable, Sendable, Identifiable {
        let id: PullID
        let date: String
        let year: String
        let name: String
        let art: URL?
        let attribute: Attribute?
        let outcome: String
        let pity: Int
        let fraction: Double
        let tone: PullsBoard.Tone
        let firstBeyondHoYo: Bool
    }

    let subtitle: String
    let channel: SignalChannel
    let stats: [Stat]
    let percentile: Int?
    let narrative: String?
    let rowsTitle: String
    let rowsMeta: String
    let rows: [Row]
    let keptSince: String
    let isEmpty: Bool

    init(_ inputs: PublicInputs, channel: SignalChannel, engine: GachaProbabilityEngine = GachaProbabilityEngine()) {
        let format = PullsFormat(region: inputs.region)
        let catalog = inputs.catalog
        let history = inputs.uid.map { inputs.archive.pulls.history(of: $0) } ?? PullHistory()
        let model = engine.model(for: channel)
        let luck = PullLuck(history: history, channel: channel, standardPool: catalog.standardPool.itemIDs,
                            engine: engine)
        let summary = luck.summary
        let since = SignalSearchImporter.keptSince(inputs.now, on: inputs.region)
        self.channel = channel
        isEmpty = summary.totalPulls == 0
        let earliest = history.records.map(\.time).min()
        subtitle = "\(PullsFormat.number(history.records.count)) pulls"
            + (earliest.map { " · since \(format.monthYear($0))" } ?? "")
        keptSince = format.day(since)

        let odds = channel == .wEngine ? "75/25" : "50/50"
        var stats: [Stat] = []
        let rateNow = Int((luck.featuredRate * 100).rounded())
        if let rate = luck.fiftyFiftyRate {
            let played = summary.fiftyFiftyWins + summary.fiftyFiftyLosses
            stats.append(Stat(title: "\(odds) win rate", figure: "\(Int((rate * 100).rounded()))", unit: "%",
                              detail: "\(summary.fiftyFiftyWins) of \(played) · rates say \(rateNow)",
                              tone: rate >= luck.featuredRate ? .green : .amber))
        } else {
            stats.append(Stat(title: "S-ranks", figure: "\(summary.sRanks.count)", unit: nil,
                              detail: "in \(PullsFormat.number(summary.totalPulls)) pulls", tone: .text))
        }
        if let average = summary.averagePullsPerS {
            stats.append(Stat(title: "Avg S-rank pity", figure: String(format: "%.1f", average), unit: nil,
                              detail: String(format: "Rates say %.1f", luck.expectedPity),
                              tone: average > luck.expectedPity ? .amber : .green))
        }
        self.stats = stats
        percentile = luck.percentile.map { Int($0.rounded()) }
        narrative = Self.narrative(luck, odds: "\(odds)s")

        rowsTitle = "S-ranks"
        rowsMeta = "\(summary.sRanks.count) in \(PullsFormat.number(summary.totalPulls)) pulls"
        var crossed = false
        rows = summary.sRanks.reversed().map { pull in
            let record = pull.record
            let beyond = !crossed && record.time < since
            if beyond { crossed = true }
            let agent = record.kind == .agent ? catalog.agent(AgentID(record.itemID)) : nil
            let engine = record.kind == .wEngine ? catalog.wEngine(record.itemID) : nil
            let outcome = switch pull.outcome {
            case .won: "Won the \(odds)"
            case .lost: "Lost the \(odds)"
            case .guaranteed: "Guaranteed"
            case .noFiftyFifty: "S-rank"
            }
            let date = format.monthDayCaps(record.time)
            return Row(id: record.id, date: date.day, year: date.year, name: agent?.name ?? record.name,
                       art: inputs.remoteArt ? agent?.portrait ?? engine?.icon : nil, attribute: agent?.attribute,
                       outcome: outcome, pity: pull.pity, fraction: Double(pull.pity) / Double(model.hardPity),
                       tone: pull.pity >= model.softPityStart ? .amber : .green, firstBeyondHoYo: beyond)
        }
    }

    static func narrative(_ luck: PullLuck, odds: String) -> String? {
        guard luck.summary.totalPulls > 0 else { return nil }
        var fifty: (text: String, lucky: Bool)?
        if let rate = luck.fiftyFiftyRate {
            let lucky = rate > luck.featuredRate + 1e-9, unlucky = rate < luck.featuredRate - 1e-9
            fifty = ("Your \(odds) ran " + (lucky ? "lucky" : unlucky ? "unlucky" : "even"), !unlucky)
        }
        var pity: (text: String, lucky: Bool)?
        if let average = luck.summary.averagePullsPerS {
            let late = Int((average - luck.expectedPity).rounded())
            pity = late > 0 ? ("S-ranks came \(late) \(late == 1 ? "pull" : "pulls") late on average", false)
                : late < 0 ? ("S-ranks came \(-late) \(late == -1 ? "pull" : "pulls") early on average", true)
                : ("S-ranks came right on time", true)
        }
        let first: String
        switch (fifty, pity) {
        case let (fifty?, pity?): first = fifty.text + (fifty.lucky == pity.lucky ? ", and " : ", but ") + pity.text
        case let (fifty?, nil): first = fifty.text
        case let (nil, pity?): first = pity.text.prefix(1).uppercased() + pity.text.dropFirst()
        case (nil, nil): first = ""
        }
        let total = PullsFormat.number(luck.summary.totalPulls)
        let second = "Exact odds at the published rates for your \(total) pulls."
        return first.isEmpty ? second : first + ". " + second
    }
}
