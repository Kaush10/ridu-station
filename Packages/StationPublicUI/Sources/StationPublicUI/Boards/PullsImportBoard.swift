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

    /// What this import means for Plan. Saving or checking History never writes Plan.
    struct Handoff: Hashable {
        let symbol: String
        let title: String
        var detail: String?
        var offersReview = false
    }

    static let privateLinkNote = "Link read once, never saved."
    static let freshLinkSteps = ["Refresh history in your tracker", "Copy a fresh Signal Search link", "Paste it here"]

    let header: String
    let key: Key
    let title: String
    var figure: Int?
    var figureLabel: String?
    var meta: String?
    var message: String?
    var rows: [Row] = []
    var steps: [String] = []
    var checks: [PullImportFlow.Source.Check] = []
    var progress: Progress?
    var account: String?
    var otherAccount: String?
    var checkedAt: String?
    var footnote: String?
    var showsLink = false
    var handoff: Handoff?

    private static func skipped(_ count: Int) -> String? {
        guard count > 0 else { return nil }
        return "\(PullsFormat.number(count)) rerun \(count == 1 ? "pull" : "pulls") excluded. Rerun channels track pity separately."
    }

    init(_ flow: PullImportFlow, inputs: PublicInputs) {
        let format = PullsFormat(region: inputs.region)
        switch flow {
        case .idle:
            header = "Import history"
            title = "From a PC tracker"
            steps = [
                "Export Signal Search as UIGF v4 JSON. In Starward, choose Import & Export → UIGF v4.2.",
                "Save it to iCloud Drive or a private folder you can open in Files on this iPhone.",
                "Check the UID and pull count before saving.",
            ]
            key = .paste("Paste Signal Search link")
        case .fileError(let reason):
            header = "Import history"
            title = "Couldn’t import file"
            message = reason
            key = .paste("Paste Signal Search link")
            footnote = "No pulls were added."
        case .reading(.file, _, _):
            header = "Import history"
            title = "Reading file…"
            key = .stop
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
        case .preview(let source, let summary):
            header = "Review import"
            title = "New pulls"
            figure = summary.addedCount
            let channels = SignalChannel.importOrder.filter { summary.added[$0, default: 0] > 0 }
            meta = "Across \(channels.count) \(channels.count == 1 ? "channel" : "channels")"
            rows = SignalChannel.importOrder.map { Row(channel: $0, detail: PullsFormat.number(summary.added[$0, default: 0])) }
            account = summary.uid.map(Self.maskedUID)
            showsLink = source != .file
            handoff = Handoff(symbol: "tray", title: "History only", detail: "Plan stays as is.")
            key = .add("Save \(PullsFormat.number(summary.addedCount)) pulls")
            message = Self.skipped(summary.skippedReruns)
            if showsLink { footnote = Self.privateLinkNote }
        case .nothingNew(.file, let summary):
            header = "Import history"
            title = "Already imported"
            message = Self.skipped(summary?.skippedReruns ?? 0) ?? "All pulls in this file are in History."
            key = .viewHistory
        case .nothingNew(_, let summary?):
            header = "Import history"
            title = "Up to date"
            figure = 0
            figureLabel = "new pulls"
            meta = "All \(PullsFormat.number(summary.progress.read)) pulls already saved."
            checkedAt = format.timestamp(summary.importedAt)
            message = "New pulls take time to appear in-game. Try again later."
            handoff = Self.handoff(for: summary.uid, inputs: inputs)
            key = .viewHistory
        case .nothingNew(_, nil):
            header = "Import history"
            title = "No pulls found"
            figure = 0
            figureLabel = "pulls read"
            message = "Signal Search returns the past \(SignalSearchImporter.keptMonths) months."
            key = .viewHistory
        case .otherUID(let source, let uid):
            header = "Check account"
            title = "Different account"
            meta = source == .file ? "File belongs to another UID." : "Link belongs to another UID."
            account = inputs.uid.map(Self.maskedUID)
            otherAccount = Self.maskedUID(uid)
            message = "Switch accounts or choose a matching export."
            key = .paste(source == .file ? "Paste Signal Search link" : "Paste a different link")
            footnote = "Nothing was saved."
        case .added(let source, let receipt, let channels):
            header = "Import complete"
            title = "Saved to History"
            figure = receipt.count
            figureLabel = receipt.count == 1 ? "pull" : "pulls"
            meta = "\(channels) \(channels == 1 ? "channel" : "channels")"
            account = Self.maskedUID(receipt.uid)
            message = Self.skipped(receipt.skippedReruns)
            if source != .file { handoff = Self.handoff(for: receipt.uid, inputs: inputs) }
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
                message = "A HoYoLAB stats page won’t work. Use a Signal Search link or a UIGF file from your PC tracker."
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

    private static func handoff(for uid: GameUID?, inputs: PublicInputs) -> Handoff? {
        guard let uid, uid == inputs.uid else { return nil }
        let review = PullsPityTransfer(uid: uid, archive: inputs.archive, standardPool: inputs.catalog.standardPool)
        let unverified = review.rows.filter { $0.imported == nil }
        let offers = review.offers
        if let first = offers.first {
            let title: String
            var detail = "Plan stays as is until you choose."
            switch offers.count {
            case 1:
                title = "\(first.channel.pityTitle) pity differs from Plan"
                if let imported = first.imported {
                    detail = "Plan \(first.channel.pityReadout(first.planned)). "
                        + "History \(first.channel.pityReadout(imported))."
                }
            case 2: title = "\(offers.map { $0.channel.pityTitle }.joined(separator: " and ")) differ from Plan"
            default: title = "\(offers.count) channels differ from Plan"
            }
            return Handoff(symbol: "arrow.left.arrow.right", title: title, detail: detail, offersReview: true)
        }
        if unverified.count == review.rows.count {
            return Handoff(symbol: "questionmark.circle", title: "Pity unverified",
                           detail: "Plan can’t be compared without a verified streak from your last S-rank.")
        }
        if unverified.isEmpty { return Handoff(symbol: "checkmark.circle", title: "Plan matches History") }
        return Handoff(symbol: "checkmark.circle", title: "Verified pity matches Plan",
                       detail: "Unverified · \(unverified.map { $0.channel.pityTitle }.joined(separator: ", ")).")
    }

    static func maskedUID(_ uid: GameUID) -> String {
        "•••• \(uid.rawValue.suffix(4))"
    }
}
