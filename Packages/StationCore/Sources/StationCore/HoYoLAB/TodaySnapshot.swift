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

        public func isLastDay(at now: Date) -> Bool {
            daysLeft(at: now) == 0
        }

        public func daysLeft(at now: Date) -> Int? {
            guard case .active(let expiresAt) = self, expiresAt > now else { return nil }
            return Int(expiresAt.timeIntervalSince(now) / 86_400)
        }

        /// Pass a claim status for the game day containing `now`.
        public func polychromesToCome(at now: Date, claimedToday: Bool?) -> Int {
            guard let days = daysLeft(at: now) else { return 0 }
            return (days + (claimedToday == true ? 0 : 1)) * Self.dailyPolychromes
        }
    }

    public struct MemberCard: Hashable, Sendable {
        public var isActive: Bool { expiresAt != nil }
        public let daysRemaining: Int?
        public let expiresAt: Date?
        /// Claim status at the time of the snapshot.
        public let claimedToday: Bool?
        public var polychromesRemaining: Int { (daysRemaining ?? 0) * InterKnotPass.dailyPolychromes }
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

    public func polychromesToCome(at now: Date, clock: GameClock) -> Int {
        let isSameGameDay = clock.day(containing: readAt) == clock.day(containing: now)
        return interKnotPass.polychromesToCome(at: now, claimedToday: isSameGameDay ? memberCardClaimedToday : nil)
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
