import Foundation

public enum CodexReference: Hashable, Sendable {
    case online, offline
    case saved(Date)

    public init(offline: Bool, catalog: Date?, cycle: Date? = nil) {
        guard offline else { self = .online; return }
        self = [catalog, cycle].compactMap { $0 }.min().map(Self.saved) ?? .offline
    }

    public func readout(in zone: TimeZone) -> String? {
        guard case .saved(let date) = self else { return nil }
        return CachedFormatters.shared.codexOfflineReadout(catalogSavedAt: date, cycleSavedAt: nil, timeZone: zone)
    }

    public func drawerText(in zone: TimeZone) -> String? {
        guard case .saved(let date) = self else { return nil }
        let stamp = CachedFormatters.shared.referenceDate(date, format: "EEE d MMM · HH:mm", timeZone: zone)
        return "Saved reference · \(stamp)"
    }
}

/// GP1. A request belongs to one resource. Only that request may settle the current load.
public struct CodexRead: Sendable {
    public enum Phase: Hashable, Sendable {
        case idle, loading, failed(retryable: Bool), loaded
    }

    public private(set) var phase = Phase.idle
    public private(set) var request: UUID?
    public private(set) var failureFeedback = 0
    private var failures = 0

    public init() {}

    @discardableResult
    public mutating func start() -> UUID? {
        guard phase == .idle else { return nil }
        return begin()
    }

    @discardableResult
    public mutating func retry() -> UUID? {
        guard phase == .failed(retryable: true) else { return nil }
        return begin()
    }

    private mutating func begin() -> UUID {
        let id = UUID()
        phase = .loading
        request = id
        return id
    }

    public mutating func finish(_ id: UUID, success: Bool, retryable: Bool = true) {
        guard request == id else { return }
        request = nil
        phase = success ? .loaded : .failed(retryable: retryable)
        if !success {
            failures += 1
            if failures == 2 { failureFeedback += 1 }
        }
    }

    public mutating func reset() {
        request = nil
        phase = .idle
        failures = 0
    }
}
