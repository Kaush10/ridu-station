import Foundation
import StationCore

nonisolated enum PullImportFlow: Hashable, Sendable {
    struct Pasted: Hashable, Sendable {
        struct Check: Hashable, Sendable {
            let name: String
            let found: Bool
        }

        let shown: String
        let isLink: Bool
        let checks: [Check]

        init(_ text: String) {
            shown = PullImportFlow.shown(text)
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
    case otherUID(link: Pasted, summary: SignalSearchImporter.Summary)
    case added(link: Pasted, count: Int)
    case failed(link: Pasted, error: SignalSearchImporter.ImportError)

    enum Event: Hashable, Sendable {
        case youPaste(Pasted)
        case importer(SignalSearchImporter.State, selected: GameUID?)
        case progress(SignalSearchImporter.Progress)
        case youStop
        case youAdd
        case youClose
    }

    func on(_ event: Event) -> PullImportFlow {
        switch (self, event) {
        case (.reading, .youPaste), (.reading, .youAdd):
            return self
        case (_, .youPaste(let link)):
            return .reading(link: link, state: .validating, progress: SignalSearchImporter.Progress())
        case (.reading(let link, _, _), .importer(let state, let selected)):
            switch state {
            case .idle: return .idle
            case .validating, .fetching: return .reading(link: link, state: state, progress: progress)
            case .failed(.emptyHistory): return .nothingNew(link: link, summary: nil)
            case .failed(let error): return .failed(link: link, error: error)
            case .completed(let summary):
                if let uid = summary.uid, let selected, uid != selected { return .otherUID(link: link, summary: summary) }
                if selected == nil, summary.uid == nil, !summary.newRecords.isEmpty {
                    return .failed(link: link, error: .unexpectedResponse(retcode: nil))
                }
                return summary.newRecords.isEmpty ? .nothingNew(link: link, summary: summary)
                    : .preview(link: link, summary: summary)
            }
        case (.reading(let link, let state, _), .progress(let progress)):
            return .reading(link: link, state: state, progress: progress)
        case (.reading, .youStop), (_, .youClose):
            return .idle
        case (.preview(let link, let summary), .youAdd):
            return .added(link: link, count: summary.newRecords.count)
        default:
            return self
        }
    }

    var isReading: Bool { if case .reading = self { true } else { false } }

    var progress: SignalSearchImporter.Progress {
        switch self {
        case .reading(_, _, let progress): progress
        case .preview(_, let summary), .otherUID(_, let summary): summary.progress
        case .nothingNew(_, let summary): summary?.progress ?? SignalSearchImporter.Progress()
        default: SignalSearchImporter.Progress()
        }
    }

    var link: Pasted? {
        switch self {
        case .idle: nil
        case .reading(let link, _, _), .preview(let link, _), .nothingNew(let link, _), .otherUID(let link, _),
             .added(let link, _), .failed(let link, _): link
        }
    }

    static func shown(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed), let host = components.host, !host.isEmpty else {
            return trimmed.isEmpty ? "Nothing pasted" : "Not a link"
        }
        let bareHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        let hasKey = components.percentEncodedQueryItems?.contains { $0.name == "authkey" } == true
        let path = components.path.split(separator: "/").last.map { "/…/\($0)" } ?? ""
        return bareHost + (hasKey ? "\(path)?authkey=••••••••" : components.path)
    }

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
