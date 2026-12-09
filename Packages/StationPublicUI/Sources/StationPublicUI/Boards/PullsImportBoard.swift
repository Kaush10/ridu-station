import Foundation
import StationCore

struct PullsImportBoard: Hashable, Sendable {
    enum Lamp: Hashable, Sendable {
        case green, amber, red, unlit, spinning
    }

    enum Key: Hashable, Sendable {
        case paste(String)
        case add(String)
        case stop
        case done
    }

    struct Column: Hashable, Sendable {
        let title: String
        let figure: String
        let detail: String
        let lit: Bool
    }

    struct Row: Hashable, Sendable {
        let title: String
        let state: String
        let active: Bool
    }

    struct Progress: Hashable, Sendable {
        let fraction: Double
        let newest: String
        let reached: String
        let oldest: String
    }

    struct Change: Hashable, Sendable {
        let title: String
        let detail: String
        let name: String?
        let art: URL?
        let attribute: Attribute?
    }

    let field: String
    let fieldIsEmpty: Bool
    let lamp: Lamp
    let title: String
    let meta: String?
    let message: String?
    let steps: [String]
    let checks: [PullImportFlow.Pasted.Check]
    let progress: Progress?
    let rows: [Row]
    let columns: [Column]
    let change: Change?
    let key: Key
    let footnote: String

    static let freshLinkSteps = ["Open Signal Search history in the game", "Copy its link again",
                                 "Come back and paste it here"]

    init(_ flow: PullImportFlow, inputs: PublicInputs, engine: GachaProbabilityEngine = GachaProbabilityEngine()) {
        let format = PullsFormat(region: inputs.region)
        let since = SignalSearchImporter.keptSince(inputs.now, on: inputs.region)
        func window(_ read: SignalSearchImporter.Progress?) -> String {
            "\(format.day(since)) – \(format.day(read?.newest ?? inputs.now))"
        }
        let pool = inputs.catalog.standardPool.itemIDs
        field = flow.link?.shown ?? "Paste your Signal Search link"
        fieldIsEmpty = flow.link == nil
        var steps: [String] = [], checks: [PullImportFlow.Pasted.Check] = [], rows: [Row] = []
        var progress: Progress?, columns: [Column] = [], change: Change?, meta: String?, message: String?

        func columnsOf(_ history: PullHistory) -> [Column] {
            SignalChannel.pullsOrder.map { channel in
                let summary = history.summary(of: channel, standardPool: pool)
                let model = engine.model(for: channel)
                let detail: String
                switch channel {
                case .exclusive: detail = summary.isGuaranteed ? "Guaranteed" : "50/50"
                case .wEngine: detail = summary.isGuaranteed ? "Guaranteed" : "75/25 open"
                case .bangboo, .stable: detail = "of \(model.hardPity)"
                }
                return Column(title: channel == .exclusive ? "Agent" : channel.pullsTitle, figure: "\(summary.pity)",
                              detail: detail, lit: summary.isGuaranteed)
            }
        }

        switch flow {
        case .idle:
            lamp = .unlit
            title = "Where the link comes from"
            steps = Self.freshLinkSteps.enumerated().map { $0.offset == 1 ? "Copy its link" : $0.element }
            key = .paste("Paste link")
            footnote = "Read once, never saved."
        case .reading(_, let state, let read):
            lamp = .spinning
            if case .fetching(let channel, let page, _) = state {
                title = "Fetching page \(page)"
                let order = SignalChannel.importOrder
                let at = order.firstIndex(of: channel) ?? 0
                rows = order.enumerated().map { index, each in
                    let state = index < at ? "Done" : index == at ? "Page \(page)" : index == at + 1 ? "Next" : "Waiting"
                    return Row(title: each.pullsTitle, state: state, active: index == at)
                }
            } else {
                title = "Checking the link"
                rows = SignalChannel.importOrder.map { Row(title: $0.pullsTitle, state: "Waiting", active: false) }
            }
            meta = "\(PullsFormat.number(read.read)) pulls read"
            let newest = read.newest ?? inputs.now
            let span = newest.timeIntervalSince(since)
            let elapsed = read.oldest.map { newest.timeIntervalSince($0) } ?? 0
            progress = Progress(fraction: span > 0 ? min(1, max(0, elapsed / span)) : 0,
                                newest: format.day(newest),
                                reached: read.oldest.map { "Back to \(format.day($0))" } ?? "",
                                oldest: format.day(since))
            key = .stop
            footnote = "HoYo sends \(SignalSearchImporter.pageSize) pulls a page. Keep the app open."
        case .preview(_, let summary):
            lamp = .green
            title = "Read \(PullsFormat.number(summary.progress.read)) pulls"
            meta = window(summary.progress)
            columns = columnsOf(summary.history)
            change = Self.change(summary, inputs: inputs, format: format, pool: pool)
            key = .add("Add \(PullsFormat.number(summary.newRecords.count)) to my archive")
            if inputs.uid == nil, let uid = summary.uid {
                footnote = "Creates a profile for UID \(uid.rawValue) and sets pity and the guarantee. "
                    + "Your wallet stays as you set it. The link is read once and never saved."
            } else {
                footnote = "Sets pity and the guarantee. Your wallet stays as you set it. The link is read once and never saved."
            }
        case .nothingNew(_, let summary?):
            lamp = .green
            title = "Read \(PullsFormat.number(summary.progress.read)) pulls"
            meta = window(summary.progress)
            columns = columnsOf(summary.history)
            change = Change(title: "Nothing new since your archive", detail: "Pity already follows these pulls.",
                            name: nil, art: nil, attribute: nil)
            key = .done
            footnote = "History and pity unchanged."
        case .nothingNew(_, nil):
            lamp = .unlit
            title = "Read 0 pulls in 6 months"
            meta = window(nil)
            message = "The link works, but this account has no pulls in the last \(SignalSearchImporter.keptMonths) "
                + "months, and HoYo keeps no more than that."
            columns = columnsOf(PullHistory())
            change = Change(title: "Nothing to change",
                            detail: "Pity stays where you set it. Pull once in game, then import again.",
                            name: nil, art: nil, attribute: nil)
            key = .done
            footnote = "History and pity unchanged."
        case .otherUID(_, let summary):
            lamp = .amber
            title = "Another account's UID"
            message = "This link reads UID \(summary.uid?.rawValue ?? "unknown"), not the account selected here. "
                + "Switch accounts, or paste this account's link."
            key = .paste("Paste a new link")
            footnote = "Nothing imported. History and pity unchanged."
        case .added(_, let count):
            lamp = .green
            title = "Added \(PullsFormat.number(count)) pulls"
            message = "Pity and the guarantee now follow your history."
            key = .done
            footnote = "The link was read once and not saved."
        case .failed(let link, let error):
            lamp = .red
            key = .paste(error == .invalidURL ? "Paste again" : "Paste a new link")
            footnote = "Nothing imported. History and pity unchanged."
            switch error {
            case .expiredAuthkey:
                title = "Link expired"
                message = "Signal Search links stop working after 24 hours. Get a fresh one:"
                steps = Self.freshLinkSteps
            case .invalidURL:
                title = "Not a Signal Search link"
                meta = "From clipboard"
                message = link.isLink ? "The clipboard holds a link to \(link.shown). A Signal Search link has all of these in it:"
                    : "The clipboard holds text, not a link. A Signal Search link has all of these in it:"
                checks = link.checks
            case .rateLimited:
                title = "HoYo asked to slow down"
                message = "Wait a minute, then paste the link again."
            case .unsupportedServer:
                title = "Unsupported UID"
                message = GameUID.globalServerErrorMessage
            case .network:
                title = "The connection dropped"
                message = "Nothing was read. Paste the link again to retry."
            case .emptyHistory:
                title = "Read 0 pulls in 6 months"
                message = "HoYo keeps no pulls for this account."
            case .unexpectedResponse(let retcode):
                title = "HoYo couldn't read the history"
                message = retcode.map { "HoYo answered with code \($0). Paste the link again, or get a fresh one." }
                    ?? "HoYo's answer didn't read as a history. Paste the link again, or get a fresh one."
            }
        }
        self.steps = steps
        self.checks = checks
        self.rows = rows
        self.progress = progress
        self.columns = columns
        self.change = change
        self.meta = meta
        self.message = message
    }

    private static func change(_ summary: SignalSearchImporter.Summary, inputs: PublicInputs, format: PullsFormat,
                               pool: Set<Int>) -> Change {
        let fresh = Set(summary.newRecords.map(\.id))
        let sRanks = SignalChannel.pullsOrder.flatMap { channel in
            summary.history.summary(of: channel, standardPool: pool).sRanks.filter { fresh.contains($0.id) }
        }
        .sorted { $0.record.time < $1.record.time }
        let title = "\(PullsFormat.number(summary.newRecords.count)) new since your archive"
        guard let latest = sRanks.last else {
            return Change(title: title, detail: "No S-ranks among them", name: nil, art: nil, attribute: nil)
        }
        let agent = latest.record.kind == .agent ? inputs.catalog.agent(AgentID(latest.record.itemID)) : nil
        let odds = latest.record.channel == .wEngine ? "75/25" : "50/50"
        let outcome = switch latest.outcome {
        case .won: "won the \(odds)"
        case .lost: "lost the \(odds)"
        case .guaranteed: "guaranteed"
        case .noFiftyFifty: "S-rank"
        }
        let name = agent?.name ?? latest.record.name
        let count = sRanks.count == 1 ? "1 S-rank" : "\(sRanks.count) S-ranks"
        return Change(title: title, detail: "\(count) · \(name), \(format.day(latest.record.time)), \(outcome)",
                      name: name, art: inputs.remoteArt ? agent?.portrait : nil, attribute: agent?.attribute)
    }
}
