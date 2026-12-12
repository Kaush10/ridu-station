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

/// M12. One resource's failures in a row: the second asks for failure feedback once, and a success starts again.
public struct FailureStreak: Hashable, Sendable {
    /// Rises by one each time a second failure in a row asks for feedback and never falls, so a view plays the
    /// feedback when it rises.
    public private(set) var feedback = 0
    private var failures = 0

    public init() {}

    public mutating func record(success: Bool) {
        guard !success else {
            failures = 0
            return
        }
        failures += 1
        if failures == 2 { feedback += 1 }
    }

    /// A new resource counts its failures from zero. `feedback` keeps its value, so the switch plays nothing.
    public mutating func restart() {
        failures = 0
    }
}

/// GP1. A request belongs to one resource. Only that request may settle the current load.
public struct CodexRead: Sendable {
    public enum Phase: Hashable, Sendable {
        case idle, loading, failed(retryable: Bool), loaded
    }

    public private(set) var phase = Phase.idle
    public private(set) var request: UUID?
    private var failures = FailureStreak()
    public var failureFeedback: Int { failures.feedback }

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
        failures.record(success: success)
    }

    public mutating func reset() {
        request = nil
        phase = .idle
        failures.restart()
    }
}
