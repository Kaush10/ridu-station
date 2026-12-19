import Foundation

public struct BackupBatteryEstimate: Hashable, Sendable {
    /// Maximum backup battery reserve stored in-game once the primary tank is full.
    public static let maxGained = 2_400

    public let gainedSinceCap: Int
    public var rateSeconds: Int { Self.interval }
    public var isEstimated: Bool { true }

    fileprivate static let interval = 1_080
}

public struct BatteryReading: Hashable, Codable, Sendable {
    public enum Provenance: Hashable, Codable, Sendable {
        case live(readAt: Date)
        case estimated(from: Date)
    }

    public enum Semantic: String, Codable, Sendable {
        case green, amber, backupBlue, overdueRed
    }

    public static let secondsPerCharge = 360

    public let current: Int
    public let max: Int
    public let fullAt: Date
    public let provenance: Provenance
    /// The cap forecast from an under-cap read, carried forward while observations support it.
    public let observedFullAt: Date?

    public init(current: Int, max: Int, fullAt: Date, provenance: Provenance) {
        self.init(current: current, max: max, fullAt: fullAt, provenance: provenance,
                  observedFullAt: Self.forecast(current: current, max: max, fullAt: fullAt, provenance: provenance))
    }

    private init(current: Int, max: Int, fullAt: Date, provenance: Provenance, observedFullAt: Date?) {
        self.current = current
        self.max = max
        self.fullAt = fullAt
        self.provenance = provenance
        self.observedFullAt = observedFullAt
    }

    public func estimated(at now: Date) -> BatteryReading {
        let secondsUntilFull = Swift.max(0, fullAt.timeIntervalSince(now))
        let ticks = (secondsUntilFull / Double(Self.secondsPerCharge)).rounded(.up)
        let missing = Int(exactly: ticks) ?? Int.max
        let (projected, underflow) = max.subtractingReportingOverflow(missing)
        let estimate = underflow ? current : Swift.max(current, projected)
        return BatteryReading(current: estimate, max: max, fullAt: fullAt, provenance: .estimated(from: origin),
                              observedFullAt: observedFullAt)
    }

    public func semantic(at now: Date) -> Semantic {
        let current = estimated(at: now).current
        if current >= max {
            return observedFullAt.map { now.timeIntervalSince($0) >= 172_800 } == true ? .overdueRed : .backupBlue
        }
        return current < 200 ? .green : .amber
    }

    public func backupEstimate(at now: Date) -> BackupBatteryEstimate? {
        guard let observedFullAt, now >= observedFullAt else { return nil }
        let ticks = now.timeIntervalSince(observedFullAt) / Double(BackupBatteryEstimate.interval)
        if ticks >= Double(BackupBatteryEstimate.maxGained) {
            return BackupBatteryEstimate(gainedSinceCap: BackupBatteryEstimate.maxGained)
        }
        return Int(exactly: ticks.rounded(.down)).map(BackupBatteryEstimate.init(gainedSinceCap:))
    }

    func retainingForecast(from previous: BatteryReading) -> BatteryReading {
        guard current >= max, max == previous.max,
              case .live(let readAt) = provenance, case .live(let previousReadAt) = previous.provenance,
              readAt >= previousReadAt, let forecast = previous.observedFullAt, forecast <= readAt,
              observedFullAt.map({ forecast < $0 }) ?? true else { return self }
        return BatteryReading(current: current, max: max, fullAt: fullAt, provenance: provenance, observedFullAt: forecast)
    }

    private static func forecast(current: Int, max: Int, fullAt: Date, provenance: Provenance) -> Date? {
        guard current < max, case .live(let readAt) = provenance, fullAt > readAt else { return nil }
        return fullAt
    }

    private var origin: Date {
        switch provenance {
        case .live(let readAt): readAt
        case .estimated(let from): from
        }
    }

    private enum CodingKeys: String, CodingKey {
        case current, max, fullAt, provenance, observedFullAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let current = try container.decode(Int.self, forKey: .current)
        let max = try container.decode(Int.self, forKey: .max)
        let fullAt = try container.decode(Date.self, forKey: .fullAt)
        let provenance = try container.decode(Provenance.self, forKey: .provenance)
        let observedFullAt = try container.decodeIfPresent(Date.self, forKey: .observedFullAt)
            ?? Self.forecast(current: current, max: max, fullAt: fullAt, provenance: provenance)
        self.init(current: current, max: max, fullAt: fullAt, provenance: provenance, observedFullAt: observedFullAt)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(current, forKey: .current)
        try container.encode(max, forKey: .max)
        try container.encode(fullAt, forKey: .fullAt)
        try container.encode(provenance, forKey: .provenance)
        if observedFullAt != Self.forecast(current: current, max: max, fullAt: fullAt, provenance: provenance) {
            try container.encodeIfPresent(observedFullAt, forKey: .observedFullAt)
        }
    }
}
