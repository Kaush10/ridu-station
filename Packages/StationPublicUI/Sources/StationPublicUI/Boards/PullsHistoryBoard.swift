import Foundation
import StationCore

/// One channel of the saved pull history. Pity comes from the saved pulls, never from the plan.
struct PullsHistoryBoard: Hashable, Sendable {
    struct Face: Hashable, Sendable {
        let name: String
        let art: URL?
        let attribute: Attribute?
        let kind: PullItemKind

        init(_ record: PullRecord, inputs: PublicInputs) {
            let catalog = inputs.catalog
            kind = record.kind
            switch record.kind {
            case .agent:
                let agent = catalog.agent(AgentID(record.itemID))
                name = agent?.name ?? record.name
                attribute = agent?.attribute
                art = inputs.remoteArt ? agent?.portrait : nil
            case .wEngine:
                let engine = catalog.wEngine(record.itemID)
                name = engine?.name ?? record.name
                attribute = nil
                art = inputs.remoteArt ? engine?.icon : nil
            case .bangboo:
                let bangboo = catalog.bangboo(record.itemID)
                name = bangboo?.name ?? record.name
                attribute = bangboo?.attribute
                art = inputs.remoteArt ? bangboo?.portrait : nil
            }
        }
    }

    struct SRank: Hashable, Sendable, Identifiable {
        let id: PullID
        let face: Face
        let outcome: String
        let day: String
        let moment: String
        let pity: Int
        /// Pulls past the model average, negative when early. Nil when the streak began before the saved history.
        let late: Int?
        let lost: Bool
        let guaranteesNext: Bool
        let firstBeyondHoYo: Bool
        let hasGap: Bool

        var figure: String { hasGap ? "—" : late == nil ? "\(pity)+" : "\(pity)" }

        var shortLead: String? {
            late.map { $0 == 0 ? "On average" : $0 > 0 ? "\($0) late" : "\(-$0) early" }
        }

        var lead: String {
            if hasGap { return "Missing pulls. Streak unscored" }
            guard let late else { return "Started before first saved pull. Unscored" }
            guard late != 0 else { return "Right on the average" }
            let pulls = abs(late) == 1 ? "pull" : "pulls"
            return "\(abs(late)) \(pulls) \(late > 0 ? "later" : "earlier") than average"
        }
    }

    enum Next: Hashable, Sendable {
        case guaranteed(String)
        case open(String)
        case within(Int)
        /// Counted from saved pulls that a file or a gap may have left incomplete, so an S-rank can be missing.
        case unverified
        case unknown

        var title: String {
            switch self {
            case .guaranteed: "Guaranteed"
            case .open(let odds): odds
            case .within(let pulls): pulls == 1 ? "Next pull" : "Within \(pulls) pulls"
            case .unverified: "Unverified"
            case .unknown: "Partial history"
            }
        }

        var detail: String {
            switch self {
            case .guaranteed(let item): "Next S-rank \(item)\nis the featured one"
            case .open: "Next S-rank"
            case .within: "Next S-rank"
            case .unverified: "Counted from your\nlast saved S-rank"
            case .unknown: "Start unknown"
            }
        }
    }

    struct Record: Hashable, Sendable {
        let odds: String
        let wins: Int
        let played: Int
        let guaranteed: Int
        let startUnknown: Bool
        let hasUnscoredGap: Bool

        var title: String { "\(odds)s won" }

        var detail: String {
            var notes: [String] = []
            if guaranteed > 0 {
                notes.append(guaranteed == 1 ? "1 S-rank was guaranteed, so there was no \(odds) to win."
                    : "\(guaranteed) S-ranks were guaranteed, so there was no \(odds) to win.")
            }
            if hasUnscoredGap {
                notes.append("Featured S-ranks with unknown guarantees aren’t counted.")
            } else if startUnknown { notes.append("The first may have been guaranteed, so it isn’t counted.") }
            return notes.isEmpty ? "Every S-rank here came from a \(odds)." : notes.joined(separator: " ")
        }
    }

    struct Peak: Hashable, Sendable {
        /// Pulls from the oldest saved pull to this S-rank.
        let position: Int
        let pity: Int
        let label: String
        let isFullStreak: Bool
        let hasGap: Bool
    }

    struct Percentile: Equatable, Sendable {
        let input: PullLuck.PercentileInput
        let value: Int

        @concurrent static func calculate(_ input: PullLuck.PercentileInput) async -> Self {
            Self(input: input, value: Int(input.value.rounded()))
        }
    }

    struct Input: Equatable {
        let channel: SignalChannel
        let uid: GameUID?
        let history: PullHistory
        let lastSyncedAt: Date?
        let pityEvidence: SignalSearchImporter.PityEvidence?
        let catalog: PublicCatalog
        let region: ServerRegion
        let remoteArt: Bool
        let today: Int
        let receipt: PullSyncReceipt?
        let result: Percentile?

        init(_ inputs: PublicInputs, channel: SignalChannel, receipt: PullSyncReceipt? = nil, result: Percentile? = nil) {
            self.channel = channel
            uid = inputs.uid
            history = inputs.uid.map { inputs.archive.pulls.history(of: $0) } ?? PullHistory()
            lastSyncedAt = inputs.uid.flatMap { inputs.archive.pulls.lastSyncedAt(for: $0) }
            pityEvidence = inputs.uid.flatMap { inputs.archive.pulls.pityEvidence(on: channel, for: $0) }
            catalog = inputs.catalog
            region = inputs.region
            remoteArt = inputs.remoteArt
            today = PullsFormat.serverDay(inputs.now, region: region)
            self.receipt = receipt?.uid == inputs.uid ? receipt : nil
            self.result = result
        }
    }

    /// Bounds `(lower, upper)` around `SignalSearchImporter.keptSince(now, on: region)` when an S-rank on `channel`
    /// falls on the same calendar day as the 6-month retention boundary. Nil on all other days (zero hit-path cost).
    static func retentionBounds(for history: PullHistory, channel: SignalChannel, now: Date, region: ServerRegion)
        -> (lower: Date, upper: Date)?
    {
        let day = PullsFormat.serverDay(now, region: region)
        let dayStart = Date(timeIntervalSince1970: Double(day) * 86_400 - Double(region.utcOffsetSeconds))
        let sinceStart = SignalSearchImporter.keptSince(dayStart, on: region)
        // Subtracting months can clamp consecutive dates to the same month end.
        let sinceEnd = sinceStart.addingTimeInterval(86_400)
        var intersectsDay = false
        for record in history.records where record.channel == channel && record.rarity == .s {
            if record.time >= sinceStart && record.time < sinceEnd {
                intersectsDay = true
                break
            }
        }
        guard intersectsDay else { return nil }
        let since = SignalSearchImporter.keptSince(now, on: region)
        var lower = Date.distantPast
        var upper = Date.distantFuture
        for record in history.records where record.channel == channel && record.rarity == .s {
            if record.time < since {
                if record.time > lower { lower = record.time }
            } else if record.time < upper {
                upper = record.time
            }
        }
        return (lower, upper)
    }

    @MainActor final class Memo {
        private var cached: (input: Input, board: PullsHistoryBoard, retentionBounds: (lower: Date, upper: Date)?)?

        func value(for inputs: PublicInputs, channel: SignalChannel, receipt: PullSyncReceipt? = nil,
                   result: Percentile? = nil) -> PullsHistoryBoard {
            let input = Input(inputs, channel: channel, receipt: receipt, result: result)
            if let cached, cached.input == input {
                if let bounds = cached.retentionBounds {
                    let since = SignalSearchImporter.keptSince(inputs.now, on: inputs.region)
                    if since > bounds.lower && since <= bounds.upper {
                        return cached.board
                    }
                } else {
                    return cached.board
                }
            }
            let board = PullsHistoryBoard(inputs, channel: channel, receipt: receipt, result: result)
            let bounds = PullsHistoryBoard.retentionBounds(for: input.history, channel: channel,
                                                           now: inputs.now, region: input.region)
            cached = (input, board, bounds)
            return board
        }
    }

    let channel: SignalChannel
    let model: PityModel
    let expected: Double
    /// No saved pull on any channel.
    let isArchiveEmpty: Bool
    let status: String
    let confirmation: String?

    let totalPulls: Int
    let pity: Int
    let isPityExact: Bool
    /// HoYo sent every pull since the last S-rank, so the pity and guarantee are the game's own.
    let isPityVerified: Bool
    let next: Next
    let record: Record?
    let peaks: [Peak]

    /// Newest first.
    let sRanks: [SRank]
    let average: Double?
    let averageNote: String
    let keptSince: String
    let percentileInput: PullLuck.PercentileInput?
    let percentile: Int?

    var isEmpty: Bool { totalPulls == 0 }
    var pityFigure: String { pity >= model.hardPity ? "—" : isPityExact ? "\(pity)" : "\(pity)+" }

    init(_ inputs: PublicInputs, channel: SignalChannel, receipt: PullSyncReceipt? = nil, result: Percentile? = nil,
         engine: GachaProbabilityEngine = GachaProbabilityEngine(), precomputedVerifiedPity: Bool? = nil) {
        let format = PullsFormat(region: inputs.region)
        let history = inputs.uid.map { inputs.archive.pulls.history(of: $0) } ?? PullHistory()
        let luck = PullLuck(history: history, channel: channel, standardPool: inputs.catalog.standardPool.itemIDs,
                            engine: engine)
        let summary = luck.summary
        let odds = channel == .wEngine ? "75/25" : "50/50"
        let hasRoll = luck.hasFiftyFifty
        let expected = luck.expectedPity
        self.channel = channel
        model = engine.model(for: channel)
        self.expected = expected
        isArchiveEmpty = history.isEmpty

        let saved = "\(PullsFormat.number(history.records.count)) saved"
        let sync = inputs.uid.flatMap { inputs.archive.pulls.lastSyncedAt(for: $0) }
        status = sync.map { "\(saved) · Synced \(format.recent($0, now: inputs.now))" } ?? saved
        confirmation = receipt.flatMap { receipt in
            guard receipt.uid == inputs.uid else { return nil }
            return receipt.count == 1 ? "Added 1 pull" : "Added \(PullsFormat.number(receipt.count)) pulls"
        }

        totalPulls = summary.totalPulls
        pity = summary.pity
        isPityExact = summary.isPityExact
        let isPityVerified = precomputedVerifiedPity ?? (inputs.uid.flatMap {
            inputs.archive.pulls.verifiedPity(on: channel, for: $0, standardPool: inputs.catalog.standardPool)
        } != nil)
        self.isPityVerified = isPityVerified
        next = if !summary.isPityExact {
            .unknown
        } else if !isPityVerified {
            .unverified
        } else if !hasRoll {
            .within(max(1, model.hardPity - summary.pity))
        } else if summary.isGuaranteed {
            .guaranteed(channel == .wEngine ? "W-Engine" : "Agent")
        } else {
            .open(odds)
        }
        record = hasRoll ? Record(odds: odds, wins: summary.fiftyFiftyWins,
                                  played: summary.fiftyFiftyWins + summary.fiftyFiftyLosses,
                                  guaranteed: summary.sRanks.count { $0.outcome == .guaranteed },
                                  startUnknown: summary.sRanks.first?.outcome == .noFiftyFifty,
                                  hasUnscoredGap: summary.sRanks.contains { $0.hasGap && $0.outcome == .noFiftyFifty }) : nil

        let since = SignalSearchImporter.keptSince(inputs.now, on: inputs.region)
        keptSince = format.day(since)
        var crossed = false
        sRanks = summary.sRanks.reversed().enumerated().map { index, pull in
            let beyond = !crossed && pull.record.time < since
            if beyond { crossed = true }
            let day = format.recentDay(pull.record.time, now: inputs.now)
            return SRank(id: pull.id, face: Face(pull.record, inputs: inputs),
                         outcome: Self.outcome(pull.outcome, odds: odds, hasRoll: hasRoll),
                         day: day,
                         moment: "\(day), \(format.time(pull.record.time))",
                         pity: pull.pity,
                         late: pull.isFullStreak ? Int((Double(pull.pity) - expected).rounded()) : nil,
                         lost: pull.outcome == .lost,
                         guaranteesNext: index == 0 && isPityVerified && summary.isGuaranteed,
                         firstBeyondHoYo: beyond, hasGap: pull.hasGap)
        }
        var position = 0
        peaks = zip(summary.sRanks, sRanks.reversed()).map { pull, row in
            position += pull.pity
            return Peak(position: position, pity: pull.pity, label: "\(row.face.name) \(row.figure)",
                        isFullStreak: pull.isFullStreak, hasGap: pull.hasGap)
        }

        average = summary.averagePullsPerS
        averageNote = Self.averageNote(summary, expected: expected)
        percentileInput = luck.percentileInput
        percentile = result?.input == percentileInput ? result?.value : nil
    }

    static func outcome(_ outcome: PullHistory.SRankPull.Outcome, odds: String, hasRoll: Bool) -> String {
        switch outcome {
        case .won: "Won the \(odds)"
        case .lost: "Lost the \(odds)"
        case .guaranteed: "Guaranteed"
        case .noFiftyFifty: hasRoll ? "Featured" : "S-rank"
        }
    }

    private static func averageNote(_ summary: PullHistory.ChannelSummary, expected: Double) -> String {
        let count = summary.fullStreaks.count
        guard let average = summary.averagePullsPerS else {
            if summary.sRanks.contains(where: \.hasGap) { return "Scoring resumes with the next full streak." }
            return summary.sRanks.isEmpty ? "Scoring starts after your next S-rank."
                : "First streak incomplete. Next full streak is scored."
        }
        let streaks = count == 1 ? "1 full streak" : "\(count) full streaks"
        guard count >= 5 else { return "From \(streaks), too few to show a pattern." }
        let late = Int((average - expected).rounded())
        guard late != 0 else { return "From \(streaks), right on the model average." }
        let pulls = abs(late) == 1 ? "pull" : "pulls"
        return "From \(streaks), \(abs(late)) \(pulls) \(late > 0 ? "later" : "earlier") than the model."
    }
}

/// Where one S-rank sits among the pulls the model says S-ranks arrive on.
struct PullsArrival: Hashable, Sendable {
    let pull: PullsHistoryBoard.SRank
    let model: PityModel
    let expected: Double
    /// The chance an S-rank arrives on each pull. Index 0 is always zero.
    let probabilities: [Double]
    let byPull: Double

    init(_ pull: PullsHistoryBoard.SRank, model: PityModel, expected: Double) {
        let distribution = model.pullsToNextS(pity: 0)
        self.pull = pull
        self.model = model
        self.expected = expected
        probabilities = distribution?.probabilities ?? []
        byPull = distribution?.probability(within: pull.pity) ?? 0
    }

    var arrived: String { Self.share(byPull) }
    var longer: String { Self.share(max(0, 1 - byPull)) }

    var headline: String {
        guard let late = pull.late else { return "This one isn’t scored" }
        let timing = if byPull <= Self.lucky {
            "Lucky timing"
        } else if pull.pity >= model.hardPity {
            "Hard pity"
        } else if late < 0 {
            "Earlier than average"
        } else if late == 0 {
            "Right on the average"
        } else if byPull <= Self.typical {
            "Later than average, still typical"
        } else {
            "Later than most"
        }
        return pull.lost && late < 0 ? "\(timing), lost the \(roll)" : timing
    }

    var explanation: String {
        var text: String
        if pull.hasGap {
            text = "Some pulls are missing. Exact pull count unknown."
        } else if pull.late == nil {
            text = "At least \(pull.pity) pulls, "
                + (pull.lost || model.featuredRate == 1 ? "with earlier pulls missing."
                    : "starting pity and guarantee unknown.")
        } else if byPull <= Self.lucky {
            let count = Int((byPull * 100).rounded())
            text = count < 1 ? "Fewer than 1 in 100 arrive this early."
                : "\(count <= 10 ? "Only" : "About") \(count) in 100 arrive this early."
        } else if pull.pity >= model.hardPity {
            text = "Pull \(model.hardPity) guarantees an S-rank."
        } else if byPull <= Self.typical {
            text = climb
        } else {
            let count = Int(((1 - byPull) * 100).rounded())
            text = count < 1 ? "Fewer than 1 in 100 take longer." : "Only \(count) in 100 take longer."
        }
        if pull.lost, model.featuredRate < 1 {
            text += pull.guaranteesNext ? " Your next S-rank on this channel is guaranteed featured."
                : " That guaranteed the next S-rank."
        }
        return text
    }

    private var climb: String {
        let start = model.softPityStart, end = min(model.hardPity, start + 8)
        let share = probabilities.indices.contains(end) ? probabilities[start...end].reduce(0, +) : 0
        return "About \(Int((share * 10).rounded())) in 10 S-ranks land between pulls \(start) and \(end). "
            + "Early pulls lower the average."
    }

    struct Rate: Hashable, Sendable, Identifiable {
        let title: String
        let value: String
        var id: String { title }
    }

    var rates: [Rate] {
        let base = (model.baseRate * 100).formatted(.number.precision(.fractionLength(0...1)).locale(PullsFormat.locale))
        return [Rate(title: "Pulls 1 to \(model.softPityStart - 1)", value: "\(base)% each"),
                Rate(title: "From pull \(model.softPityStart)",
                     value: "About \(Int((model.softPityStep * 100).rounded())) points more each pull"),
                Rate(title: "Pull \(model.hardPity)", value: "Always an S-rank")]
    }

    var source: String { "Rates from pull \(model.softPityStart) are a community estimate." }

    private var roll: String { model.featuredRate == 0.75 ? "75/25" : "50/50" }
    private static let lucky = 0.25, typical = 0.9

    static func share(_ value: Double) -> String {
        if value > 0, value < 0.001 { return "<0.1%" }
        if value < 1, value > 0.999 { return ">99.9%" }
        guard value > 0, value < 1 else { return value == 0 ? "0%" : "100%" }
        return value < 0.1 || value > 0.9 ? PullsFormat.decimal(value * 100) + "%" : "\(Int((value * 100).rounded()))%"
    }
}

/// Every saved pull on a channel, grouped by server day.
struct PullsLog: Sendable {
    typealias Input = PullsHistoryBoard.Input

    struct Filter: Equatable, Hashable {
        var query = ""
        var ranks: Set<Rarity> = [.s, .a]
        var kind: PullItemKind?
    }

    struct Entry: Hashable, Sendable, Identifiable {
        let id: PullID
        let face: PullsHistoryBoard.Face
        let rarity: Rarity
        let time: Date
        let pity: Int
        let isPityExact: Bool
        let sRank: PullsHistoryBoard.SRank?
        let hasGap: Bool

        var pityFigure: String { hasGap ? "—" : isPityExact ? "\(pity)" : "\(pity)+" }
    }

    struct Day: Hashable, Sendable, Identifiable {
        let id: Int
        let title: String
        let pulls: Int
        let entries: [Entry]
    }

    let board: PullsHistoryBoard
    /// Newest first.
    let days: [Day]
    let counts: [Rarity: Int]
    let kinds: Set<PullItemKind>
    private let uniqueNames: [String]

    @MainActor final class Memo {
        private var cached: (input: Input, log: PullsLog, retentionBounds: (lower: Date, upper: Date)?)?
        private var lastFiltered: (filter: Filter, days: [Day], shown: Int)?

        func filtered(for inputs: PublicInputs, channel: SignalChannel,
                      filter: Filter) -> (log: PullsLog, days: [Day], shown: Int) {
            let input = Input(inputs, channel: channel)
            let log: PullsLog
            var hit = false
            if let cached, cached.input == input {
                if let bounds = cached.retentionBounds {
                    let since = SignalSearchImporter.keptSince(inputs.now, on: inputs.region)
                    hit = since > bounds.lower && since <= bounds.upper
                } else {
                    hit = true
                }
            }
            if hit, let cached {
                log = cached.log
            } else {
                lastFiltered = nil
                let built = PullsLog(inputs, channel: channel)
                let bounds = PullsHistoryBoard.retentionBounds(for: input.history, channel: channel,
                                                               now: inputs.now, region: input.region)
                cached = (input, built, bounds)
                log = built
            }
            if let cached = lastFiltered, cached.filter == filter {
                return (log, cached.days, cached.shown)
            }
            let days = log.days(matching: filter)
            let shown = days.reduce(0) { $0 + $1.entries.count }
            lastFiltered = (filter, days, shown)
            return (log, days, shown)
        }
    }

    init(_ inputs: PublicInputs, channel: SignalChannel) {
        let format = PullsFormat(region: inputs.region)
        let history = inputs.uid.map { inputs.archive.pulls.history(of: $0) } ?? PullHistory()
        let board = PullsHistoryBoard(inputs, channel: channel)
        let sRanks = Dictionary(board.sRanks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var faces: [Int: PullsHistoryBoard.Face] = [:]
        faces.reserveCapacity(64)
        var counts: [Rarity: Int] = [:]
        var kinds: Set<PullItemKind> = []
        let region = inputs.region
        var days: [Day] = []
        var currentID = Int.min
        var currentEntries: [Entry] = []

        func close() {
            guard let first = currentEntries.first else { return }
            days.append(Day(id: currentID, title: format.recentDay(first.time, now: inputs.now),
                            pulls: currentEntries.count, entries: currentEntries))
            currentEntries.removeAll(keepingCapacity: true)
        }
        let logged = history.log(of: channel, standardPool: inputs.catalog.standardPool.itemIDs)
        for pull in logged.reversed() {
            let record = pull.record
            let face: PullsHistoryBoard.Face
            if let cached = faces[record.itemID] {
                face = cached
            } else {
                let built = PullsHistoryBoard.Face(record, inputs: inputs)
                faces[record.itemID] = built
                kinds.insert(built.kind)
                face = built
            }
            let rarity = Self.rank(record.rarity)
            counts[rarity, default: 0] += 1
            let entry = Entry(id: record.id, face: face, rarity: rarity, time: record.time, pity: pull.pity,
                              isPityExact: pull.isPityExact, sRank: sRanks[record.id], hasGap: pull.hasGap)
            let day = PullsFormat.serverDay(record.time, region: region)
            if currentID == day {
                currentEntries.append(entry)
            } else {
                close()
                currentID = day
                currentEntries.append(entry)
            }
        }
        close()
        self.board = board
        self.days = days
        self.counts = counts
        self.kinds = kinds
        var names: Set<String> = []
        names.reserveCapacity(faces.count)
        for face in faces.values { names.insert(face.name) }
        self.uniqueNames = Array(names)
    }

    /// A day keeps its full pull count, whatever the filter hides.
    func days(matching filter: Filter) -> [Day] {
        let query = filter.query.trimmingCharacters(in: .whitespacesAndNewlines)
        if filter.ranks.isEmpty { return [] }
        let includesAllRanks = filter.ranks.contains(.s) && filter.ranks.contains(.a) && filter.ranks.contains(.b)
        if query.isEmpty && filter.kind == nil && includesAllRanks {
            return days
        }
        let matchingNames: Set<String>?
        if query.isEmpty {
            matchingNames = nil
        } else {
            var matched: Set<String> = []
            for name in uniqueNames where name.localizedStandardContains(query) {
                matched.insert(name)
            }
            if matched.isEmpty { return [] }
            matchingNames = matched
        }
        let rankMask: UInt8 = (filter.ranks.contains(.s) ? 1 : 0)
            | (filter.ranks.contains(.a) ? 2 : 0)
            | (filter.ranks.contains(.b) ? 4 : 0)
        let targetKind = filter.kind
        var result: [Day] = []
        result.reserveCapacity(days.count)
        for day in days {
            var entries: [Entry] = []
            for entry in day.entries {
                let bit: UInt8 = switch entry.rarity {
                case .s: 1
                case .a: 2
                case .b, .unknown: 4
                }
                guard (rankMask & bit) != 0 else { continue }
                if let targetKind, entry.face.kind != targetKind { continue }
                if let matchingNames, !matchingNames.contains(entry.face.name) { continue }
                entries.append(entry)
            }
            if !entries.isEmpty {
                result.append(Day(id: day.id, title: day.title, pulls: day.pulls, entries: entries))
            }
        }
        return result
    }

    private static func rank(_ rarity: Rarity) -> Rarity { rarity == .unknown ? .b : rarity }
}

extension PullItemKind {
    var pullsTitle: String {
        switch self {
        case .agent: "Agent"
        case .wEngine: "W-Engine"
        case .bangboo: "Bangboo"
        }
    }
}

extension PullsFormat {
    static func serverDay(_ date: Date, region: ServerRegion) -> Int {
        Int(((date.timeIntervalSince1970 + Double(region.utcOffsetSeconds)) / 86_400).rounded(.down))
    }

    private static let shortMonths = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    func time(_ date: Date) -> String {
        let p = EndgameFormat.civilParts(date, utcOffsetSeconds: utcOffsetSeconds)
        let h12 = p.hour % 12 == 0 ? 12 : p.hour % 12
        let ampm = p.hour < 12 ? "AM" : "PM"
        return p.minute < 10 ? "\(h12):0\(p.minute) \(ampm)" : "\(h12):\(p.minute) \(ampm)"
    }

    /// "Dec 2", or "Dec 2, 2025" in another year.
    func recentDay(_ date: Date, now: Date) -> String {
        let p = EndgameFormat.civilParts(date, utcOffsetSeconds: utcOffsetSeconds)
        let n = EndgameFormat.civilParts(now, utcOffsetSeconds: utcOffsetSeconds)
        let month = Self.shortMonths[p.month - 1]
        if p.year == n.year {
            return "\(month) \(p.day)"
        }
        return "\(month) \(p.day), \(p.year)"
    }

    /// "today, 9:38 AM", or the day and time.
    func recent(_ date: Date, now: Date) -> String {
        let p = EndgameFormat.civilParts(date, utcOffsetSeconds: utcOffsetSeconds)
        let n = EndgameFormat.civilParts(now, utcOffsetSeconds: utcOffsetSeconds)
        let day: String
        if p.year == n.year && p.month == n.month && p.day == n.day {
            day = "today"
        } else {
            let month = Self.shortMonths[p.month - 1]
            day = p.year == n.year ? "\(month) \(p.day)" : "\(month) \(p.day), \(p.year)"
        }
        let h12 = p.hour % 12 == 0 ? 12 : p.hour % 12
        let ampm = p.hour < 12 ? "AM" : "PM"
        let clock = p.minute < 10 ? "\(h12):0\(p.minute) \(ampm)" : "\(h12):\(p.minute) \(ampm)"
        return "\(day), \(clock)"
    }
}
