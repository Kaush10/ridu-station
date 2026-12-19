import Foundation

public struct TodaySnapshot: Hashable, Codable, Sendable {
    public struct Meter: Hashable, Codable, Sendable {
        public let current: Int
        public let max: Int

        public init(current: Int, max: Int) {
            self.current = current
            self.max = max
        }
    }

    public struct Weekly: Hashable, Codable, Sendable {
        public let meter: Meter
        public let resetsAt: Date

        public init(meter: Meter, resetsAt: Date) {
            self.meter = meter
            self.resetsAt = resetsAt
        }
    }

    public enum ScratchCard: String, Codable, Sendable {
        case available, scratched
    }

    public enum VideoStore: String, Codable, Sendable {
        case closed, running, revenueReady
    }

    public enum InterKnotPass: Hashable, Codable, Sendable {
        case inactive
        case active(expiresAt: Date)

        public static let dailyPolychromes = 90

        public func isActive(at now: Date) -> Bool {
            guard case .active(let expiresAt) = self else { return false }
            return expiresAt > now
        }

        /// Whole 24-hour periods until expiry. `InterKnotPassProjection` counts the claims left.
        public func daysLeft(at now: Date) -> Int? {
            guard case .active(let expiresAt) = self, expiresAt > now else { return nil }
            let days = (expiresAt.timeIntervalSince(now) / 86_400).rounded(.towardZero)
            guard days.isFinite else { return nil }
            return Int(exactly: days) ?? Int.max
        }
    }

    public struct MemberCard: Hashable, Sendable {
        public var isActive: Bool { expiresAt != nil }
        public let daysRemaining: Int?
        public let expiresAt: Date?
        /// Claim status at the time of the snapshot.
        public let claimedToday: Bool?
        public var polychromesRemaining: Int {
            let days = daysRemaining ?? 0
            let (product, overflow) = days.multipliedReportingOverflow(by: InterKnotPass.dailyPolychromes)
            return overflow ? (days >= 0 ? Int.max : Int.min) : product
        }
    }

    public let uid: GameUID
    public let readAt: Date
    public private(set) var battery: BatteryReading
    public let engagement: Meter
    public let scratchCard: ScratchCard
    public let videoStore: VideoStore?
    public let interKnotPass: InterKnotPass
    public let riduWeekly: Weekly?
    public let lostVoidBounty: Weekly?
    private let memberCardClaimedToday: Bool?

    public var memberCard: MemberCard {
        let expiresAt: Date? = switch interKnotPass {
        case .active(let date) where date > readAt: date
        default: nil
        }
        return MemberCard(daysRemaining: interKnotPass.daysLeft(at: readAt), expiresAt: expiresAt,
                          claimedToday: memberCardClaimedToday)
    }

    public init(uid: GameUID, readAt: Date, battery: BatteryReading, engagement: Meter, scratchCard: ScratchCard,
                videoStore: VideoStore?, interKnotPass: InterKnotPass, riduWeekly: Weekly?, lostVoidBounty: Weekly?,
                memberCardClaimedToday: Bool? = nil) {
        self.uid = uid
        self.readAt = readAt
        self.battery = battery
        self.engagement = engagement
        self.scratchCard = scratchCard
        self.videoStore = videoStore
        self.interKnotPass = interKnotPass
        self.riduWeekly = riduWeekly
        self.lostVoidBounty = lostVoidBounty
        self.memberCardClaimedToday = memberCardClaimedToday
    }

    func retainingBatteryForecast(from previous: TodaySnapshot) -> TodaySnapshot {
        var snapshot = self
        snapshot.battery = battery.retainingForecast(from: previous.battery)
        return snapshot
    }
}
