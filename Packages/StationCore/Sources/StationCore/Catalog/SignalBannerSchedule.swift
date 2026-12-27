import Foundation

public struct SignalBannerSchedule: Hashable, Sendable {
    public struct Phase: Hashable, Sendable {
        public let version: String
        public let number: Int
        public let interval: DateInterval
        /// Agent channels first, then W-Engines, each in the feed's order.
        public let banners: [SignalBanner]
    }

    public let region: ServerRegion
    public let now: Date
    public let current: Phase?
    public let next: Phase?
    /// When the last banner of the current version ends: the next patch.
    /// `nil` when no phase is active (for example, during inter-patch maintenance gaps or before the first phase).
    public let versionEnds: Date?
    private let availableBanners: [SignalBanner]

    public init(_ banners: [SignalBanner], region: ServerRegion, at now: Date) {
        self.region = region
        self.now = now
        availableBanners = banners.filter { $0.window.status(at: now, on: region) != .ended }
            .sorted { $0.window.start.instant(on: region) < $1.window.start.instant(on: region) }
        let phases = Dictionary(grouping: banners) { PhaseKey(version: $0.version, number: $0.phase) }
            .compactMap { key, banners in Self.phase(key, banners, on: region) }
            .sorted {
                ($0.interval.start, $0.interval.end, $0.version, $0.number)
                    < ($1.interval.start, $1.interval.end, $1.version, $1.number)
            }
        current = phases.last { $0.interval.start <= now && now < $0.interval.end }
        next = phases.first { $0.interval.start > now }
        versionEnds = current.flatMap { active in
            phases.filter { $0.version == active.version }.map(\.interval.end).max()
        }
    }

    /// The banner that features `target`: one on now, else the soonest to start.
    public func banner(for target: PullTarget, in catalog: PublicCatalog) -> SignalBanner? {
        let names: [String]
        let channel: SignalBanner.Channel
        switch target.copy {
        case .mindscape:
            guard let agent = catalog.agent(target.agent) else { return nil }
            names = [agent.name, agent.fullName]
            channel = .exclusive
        case .wEngine:
            guard let engine = catalog.signatureWEngine(of: target.agent) else { return nil }
            names = [engine.name]
            channel = .wEngine
        }
        return availableBanners.first { banner in
            banner.channel == channel
                && banner.featuredS.contains { name in names.contains { $0.caseInsensitiveCompare(name) == .orderedSame } }
        }
    }

    private struct PhaseKey: Hashable {
        let version: String
        let number: Int
    }

    private static func phase(_ key: PhaseKey, _ banners: [SignalBanner], on region: ServerRegion) -> Phase? {
        let intervals = banners.map { $0.window.interval(on: region) }
        guard let start = intervals.map(\.start).min(), let end = intervals.map(\.end).max() else { return nil }
        let ordered = banners.filter { $0.channel == .exclusive } + banners.filter { $0.channel == .wEngine }
        return Phase(version: key.version, number: key.number, interval: DateInterval(start: start, end: end),
                     banners: ordered)
    }
}
