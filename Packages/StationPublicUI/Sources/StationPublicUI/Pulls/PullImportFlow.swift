import Foundation
import StationCore

nonisolated enum PullImportFlow: Hashable, Sendable {
    enum Source: Hashable, Sendable {
        struct Check: Hashable, Sendable {
            let name: String
            let found: Bool
        }

        case file
        case link([Check])

        init(_ text: String) {
            self = .link(PullImportFlow.checks(text).map { Check(name: $0.name, found: $0.found) })
        }

        var checks: [Check] {
            if case .link(let checks) = self { return checks }
            return []
        }
    }

    case fileError(String)
    case idle
    case reading(source: Source, state: SignalSearchImporter.State, progress: SignalSearchImporter.Progress)
    case preview(source: Source, summary: SignalSearchImporter.Summary)
    /// The read found nothing the archive lacks; nil when HoYo kept no pulls at all.
    case nothingNew(source: Source, summary: SignalSearchImporter.Summary?)
    case otherUID(source: Source, uid: GameUID)
    case added(source: Source, receipt: PullSyncReceipt, channels: Int)
    case failed(source: Source, error: SignalSearchImporter.ImportError)
    case checkSaveFailed(source: Source)

    enum Event: Hashable, Sendable {
        case begin(Source)
        case importer(SignalSearchImporter.State, selected: GameUID?)
        case progress(SignalSearchImporter.Progress)
        case youStop
        case youClose
    }

    func on(_ event: Event) -> PullImportFlow {
        switch (self, event) {
        case (.reading, .begin):
            return self
        case (_, .begin(let source)):
            return .reading(source: source, state: .validating, progress: SignalSearchImporter.Progress())
        case (.reading(let source, _, let progress), .importer(let state, let selected)):
            switch state {
            case .idle: return .idle
            case .validating, .fetching: return .reading(source: source, state: state, progress: progress)
            case .failed(.emptyHistory): return .nothingNew(source: source, summary: nil)
            case .failed(.differentAccount(let uid)): return .otherUID(source: source, uid: uid)
            case .failed(let error): return .failed(source: source, error: error)
            case .completed(let summary):
                guard let uid = summary.uid else {
                    return summary.newRecords.isEmpty ? .nothingNew(source: source, summary: nil)
                        : .failed(source: source, error: .unexpectedResponse(retcode: nil))
                }
                if let selected, uid != selected { return .otherUID(source: source, uid: uid) }
                return summary.newRecords.isEmpty ? .nothingNew(source: source, summary: summary)
                    : .preview(source: source, summary: summary)
            }
        case (.reading(let source, let state, _), .progress(let progress)):
            return .reading(source: source, state: state, progress: progress)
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
