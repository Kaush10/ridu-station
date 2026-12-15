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

    static let privateLinkNote = "Your link is read once and never saved."
    static let linkSteps = ["Open Signal Search history in the game", "Copy its link", "Come back and paste it here"]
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
            message = "Open Signal Search history in the game and copy its link. You can review the pulls before adding them here."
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
            footnote = "Keep the app open while history is read."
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
            meta = "All \(PullsFormat.number(summary.progress.read)) pulls read are already in History."
            checkedAt = format.timestamp(summary.importedAt)
            message = "New pulls may take time to appear in the game’s records. Try again later."
            key = .viewHistory
        case .nothingNew(_, nil):
            header = "Import history"
            title = "No pulls found"
            figure = 0
            figureLabel = "pulls read"
            message = "The game returns Signal Search records from the past \(SignalSearchImporter.keptMonths) months."
            key = .viewHistory
        case .otherUID(_, let uid):
            header = "Check account"
            title = "Different account"
            meta = "This link belongs to another UID."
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
                message = "Copy a fresh link to continue."
                steps = Self.freshLinkSteps
            case .invalidURL:
                title = "Not a Signal Search link"
                message = link.isLink ? "Check that you copied the link from the game’s Signal Search history."
                    : "Copy a link from the game’s Signal Search history."
                checks = link.checks
            case .rateLimited:
                title = "HoYo asked to slow down"
                message = "Wait a minute, then paste the link again."
            case .unsupportedServer:
                title = "Unsupported UID"
                message = GameUID.globalServerErrorMessage
            case .network:
                title = "The connection dropped"
                message = "Paste the link again to retry."
            case .emptyHistory:
                title = "No pulls found"
            case .differentAccount, .unexpectedResponse:
                title = "History couldn’t be read"
                message = "Paste the link again or copy a fresh one."
            }
        case .checkSaveFailed:
            header = "Import history"
            title = "Couldn’t save the check"
            message = "Paste the link again to retry."
            key = .paste("Paste again")
        }
    }

    static func maskedUID(_ uid: GameUID) -> String {
        "•••• \(uid.rawValue.suffix(4))"
    }
}
