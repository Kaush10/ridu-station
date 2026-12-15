import Foundation
import StationCore

nonisolated enum PullImportFlow: Hashable, Sendable {
    struct Pasted: Hashable, Sendable {
        struct Check: Hashable, Sendable {
            let name: String
            let found: Bool
        }

        let isLink: Bool
        let checks: [Check]

        init(_ text: String) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            isLink = URLComponents(string: trimmed)?.host?.isEmpty == false
            checks = PullImportFlow.checks(text).map { Check(name: $0.name, found: $0.found) }
        }
    }

    case idle
    case reading(link: Pasted, state: SignalSearchImporter.State, progress: SignalSearchImporter.Progress)
    case preview(link: Pasted, summary: SignalSearchImporter.Summary)
    /// The read found nothing the archive lacks; nil when HoYo kept no pulls at all.
    case nothingNew(link: Pasted, summary: SignalSearchImporter.Summary?)
    case otherUID(link: Pasted, uid: GameUID)
    case added(link: Pasted, receipt: PullSyncReceipt, channels: Int)
    case failed(link: Pasted, error: SignalSearchImporter.ImportError)
    case checkSaveFailed(link: Pasted)

    enum Event: Hashable, Sendable {
        case youPaste(Pasted)
        case importer(SignalSearchImporter.State, selected: GameUID?)
        case progress(SignalSearchImporter.Progress)
        case youStop
        case youClose
    }

    func on(_ event: Event) -> PullImportFlow {
        switch (self, event) {
        case (.reading, .youPaste):
            return self
        case (_, .youPaste(let link)):
            return .reading(link: link, state: .validating, progress: SignalSearchImporter.Progress())
        case (.reading(let link, _, let progress), .importer(let state, let selected)):
            switch state {
            case .idle: return .idle
            case .validating, .fetching: return .reading(link: link, state: state, progress: progress)
            case .failed(.emptyHistory): return .nothingNew(link: link, summary: nil)
            case .failed(.differentAccount(let uid)): return .otherUID(link: link, uid: uid)
            case .failed(let error): return .failed(link: link, error: error)
            case .completed(let summary):
                guard let uid = summary.uid else {
                    return summary.newRecords.isEmpty ? .nothingNew(link: link, summary: nil)
                        : .failed(link: link, error: .unexpectedResponse(retcode: nil))
                }
                if let selected, uid != selected { return .otherUID(link: link, uid: uid) }
                return summary.newRecords.isEmpty ? .nothingNew(link: link, summary: summary)
                    : .preview(link: link, summary: summary)
            }
        case (.reading(let link, let state, _), .progress(let progress)):
            return .reading(link: link, state: state, progress: progress)
        case (.reading, .youStop), (_, .youClose):
            return .idle
        default:
            return self
        }
    }

    var isReading: Bool { if case .reading = self { true } else { false } }

    static func checks(_ text: String) -> [(name: String, found: Bool)] {
        let components = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines))
        let host = components?.host ?? ""
        let items = components?.percentEncodedQueryItems ?? []
        return [
            ("hoyoverse.com", host == "hoyoverse.com" || host.hasSuffix(".hoyoverse.com")),
            ("authkey=", items.contains { $0.name == "authkey" && !($0.value ?? "").isEmpty }),
            ("game_biz=nap_global", items.contains { $0.name == "game_biz" && $0.value == "nap_global" }),
        ]
    }
}
