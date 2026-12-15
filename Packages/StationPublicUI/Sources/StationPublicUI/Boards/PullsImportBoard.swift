import Foundation
import StationCore

struct PullsImportBoard {
    enum Key: Hashable {
        case paste(String)
        case add(String)
        case stop
        case viewHistory
    }

    struct Row: Identifiable {
        let channel: SignalChannel
        let detail: String
        var active = false

        var id: SignalChannel { channel }
    }

    struct Progress {
        let fraction: Double
        let newest: String
        let reached: String
        let oldest: String
    }

    static let privateLinkNote = "Link read once, never saved."
    static let linkSteps = ["Open in-game Signal Search history", "Copy the link", "Paste it here"]
    static let freshLinkSteps = [linkSteps[0], "Copy a fresh link", linkSteps[2]]

    let header: String
    let key: Key
    let title: String
    var figure: Int?
    var figureLabel: String?
    var meta: String?
    var message: String?
    var rows: [Row] = []
    var steps: [String] = []
    var checks: [PullImportFlow.Pasted.Check] = []
    var progress: Progress?
    var account: String?
    var otherAccount: String?
    var checkedAt: String?
    var footnote: String?
    var showsLink = false
    var showsHistoryOnly = false
    var showsPityReview = false

    init(_ flow: PullImportFlow, inputs: PublicInputs) {
        let format = PullsFormat(region: inputs.region)
        switch flow {
        case .idle:
            header = "Import history"
            title = "Get a Signal Search link"
            message = "Copy your in-game Signal Search history link. Review pulls before saving."
            key = .paste("Paste Signal Search link")
            footnote = Self.privateLinkNote
        case .reading(_, let state, let read):
            header = "Import history"
            title = "Reading history…"
            figure = read.read
            showsLink = true
            let order = SignalChannel.importOrder
            if case .fetching(let channel, let page, _) = state, let current = order.firstIndex(of: channel) {
                rows = order.enumerated().map { index, channel in
                    let detail = switch index {
                    case ..<current: "Done"
                    case current: "Page \(page)"
                    case current + 1: "Next"
                    default: "Waiting"
                    }
                    return Row(channel: channel, detail: detail, active: index == current)
                }
            } else {
                rows = order.map { Row(channel: $0, detail: "Waiting") }
            }
            let since = SignalSearchImporter.keptSince(inputs.now, on: inputs.region)
            let newest = read.newest ?? inputs.now
            let span = newest.timeIntervalSince(since)
            let elapsed = read.oldest.map { newest.timeIntervalSince($0) } ?? 0
            progress = Progress(fraction: span > 0 ? min(1, max(0, elapsed / span)) : 0,
                                newest: format.day(newest),
                                reached: read.oldest.map { "Back to \(format.day($0))" } ?? "",
                                oldest: format.day(since))
            key = .stop
            footnote = "Keep app open while reading."
        case .preview(_, let summary):
            header = "Review import"
            title = "New pulls"
            figure = summary.addedCount
            let channels = SignalChannel.importOrder.filter { summary.added[$0, default: 0] > 0 }
            meta = "Across \(channels.count) \(channels.count == 1 ? "channel" : "channels")"
            rows = SignalChannel.importOrder.map { Row(channel: $0, detail: PullsFormat.number(summary.added[$0, default: 0])) }
            account = summary.uid.map(Self.maskedUID)
            showsLink = true
            showsHistoryOnly = true
            key = .add("Save \(PullsFormat.number(summary.addedCount)) pulls")
            footnote = Self.privateLinkNote
        case .nothingNew(_, let summary?):
            header = "Import history"
            title = "Up to date"
            figure = 0
            figureLabel = "new pulls"
            meta = "All \(PullsFormat.number(summary.progress.read)) pulls already saved."
            checkedAt = format.timestamp(summary.importedAt)
            message = "New pulls take time to appear in-game. Try again later."
            key = .viewHistory
        case .nothingNew(_, nil):
            header = "Import history"
            title = "No pulls found"
            figure = 0
            figureLabel = "pulls read"
            message = "Signal Search returns the past \(SignalSearchImporter.keptMonths) months."
            key = .viewHistory
        case .otherUID(_, let uid):
            header = "Check account"
            title = "Different account"
            meta = "Link belongs to another UID."
            account = inputs.uid.map(Self.maskedUID)
            otherAccount = Self.maskedUID(uid)
            message = "Switch accounts or copy a matching link."
            key = .paste("Paste a different link")
            footnote = "Nothing was saved."
        case .added(_, let receipt, let channels):
            header = "Import complete"
            title = "Saved to History"
            figure = receipt.count
            figureLabel = receipt.count == 1 ? "pull" : "pulls"
            meta = "\(channels) \(channels == 1 ? "channel" : "channels")"
            account = Self.maskedUID(receipt.uid)
            showsPityReview = true
            key = .viewHistory
        case .failed(let link, let error):
            header = "Import history"
            key = .paste(error == .invalidURL ? "Paste again" : "Paste a new link")
            footnote = "No pulls were added."
            showsLink = true
            switch error {
            case .expiredAuthkey:
                title = "Link expired"
                message = "Copy a fresh link."
                steps = Self.freshLinkSteps
            case .invalidURL:
                title = "Not a Signal Search link"
                message = link.isLink ? "Copy the link from in-game Signal Search history."
                    : "Copy a link from in-game Signal Search history."
                checks = link.checks
            case .rateLimited:
                title = "HoYo asked to slow down"
                message = "Wait a minute, then paste again."
            case .unsupportedServer:
                title = "Unsupported UID"
                message = GameUID.globalServerErrorMessage
            case .network:
                title = "Connection lost"
                message = "Paste again to retry."
            case .emptyHistory:
                title = "No pulls found"
            case .differentAccount, .unexpectedResponse:
                title = "Couldn’t read history"
                message = "Paste again or copy a fresh link."
            }
        case .checkSaveFailed:
            header = "Import history"
            title = "Couldn’t save check"
            message = "Paste again to retry."
            key = .paste("Paste again")
        }
    }

    static func maskedUID(_ uid: GameUID) -> String {
        "•••• \(uid.rawValue.suffix(4))"
    }
}
