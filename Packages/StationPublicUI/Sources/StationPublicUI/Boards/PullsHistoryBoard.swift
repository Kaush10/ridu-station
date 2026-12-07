import Foundation
import StationCore

struct PullsHistoryBoard: Hashable, Sendable {
    struct Sync: Hashable, Sendable {
        struct Pity: Hashable, Sendable {
            let channel: SignalChannel
            let pity: Int
            let detail: String
        }

        let timestamp: String
        let pity: [Pity]
        let confirmation: String?

        init(_ inputs: PublicInputs, receipt: PullSyncReceipt?, engine: GachaProbabilityEngine) {
            let planner = inputs.archive.plans.planner(of: inputs.uid)
            let lastSync = inputs.uid.flatMap { inputs.archive.pulls.lastSyncedAt(for: $0) }
                ?? planner.pity.values.filter { $0.source == .signalSearch }.compactMap(\.setAt).max()
            let format = PullsFormat(region: inputs.region)
            timestamp = lastSync.map { "Last synced · " + format.timestamp($0) } ?? "Never synced"
            pity = SignalChannel.pullsOrder.map { channel in
                let tally = planner.pity(on: channel)
                let model = engine.model(for: channel)
                let detail: String
                switch channel {
                case .exclusive: detail = tally.guaranteed ? "Guaranteed" : "50/50"
                case .wEngine: detail = tally.guaranteed ? "Guaranteed" : "75/25"
                case .bangboo, .stable: detail = "of \(model.hardPity)"
                }
                return Pity(channel: channel, pity: tally.pulls, detail: detail)
            }
            confirmation = receipt.flatMap { receipt in
                guard receipt.uid == inputs.uid else { return nil }
                return "Added \(PullsFormat.number(receipt.count)) pulls to your archive"
            }
        }
    }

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

    let sync: Sync
    let subtitle: String
    let channel: SignalChannel
    let stats: [Stat]
    struct Percentile: Sendable {
        let input: PullLuck.PercentileInput
        let value: Int

        @concurrent static func calculate(_ input: PullLuck.PercentileInput) async -> Self {
            Self(input: input, value: Int(input.value.rounded()))
        }
    }

    let percentileInput: PullLuck.PercentileInput?
    let percentile: Int?
    let narrative: String?
    let rowsTitle: String
    let rowsMeta: String
    let rows: [Row]
    let keptSince: String
    let isEmpty: Bool

    init(_ inputs: PublicInputs, channel: SignalChannel, receipt: PullSyncReceipt? = nil, result: Percentile? = nil,
         engine: GachaProbabilityEngine = GachaProbabilityEngine()) {
        sync = Sync(inputs, receipt: receipt, engine: engine)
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
                              detail: "\(summary.fiftyFiftyWins) of \(played) · published \(rateNow)%",
                              tone: rate >= luck.featuredRate ? .green : .amber))
        } else {
            stats.append(Stat(title: "S-ranks", figure: "\(summary.sRanks.count)", unit: nil,
                              detail: "in \(PullsFormat.number(summary.totalPulls)) pulls", tone: .text))
        }
        if let average = summary.averagePullsPerS {
            stats.append(Stat(title: "Avg S-rank pity", figure: PullsFormat.decimal(average), unit: nil,
                              detail: "Expected " + PullsFormat.decimal(luck.expectedPity),
                              tone: average > luck.expectedPity ? .amber : .green))
        }
        self.stats = stats
        percentileInput = luck.percentileInput
        percentile = result?.input == percentileInput ? result?.value : nil
        narrative = Self.narrative(luck, odds: "\(odds)s")

        rowsTitle = "S-Rank Timeline"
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
