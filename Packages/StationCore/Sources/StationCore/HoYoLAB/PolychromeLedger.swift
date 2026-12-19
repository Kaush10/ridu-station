import Foundation

public enum PolychromeLedger: Hashable, Codable, Sendable {
    case available(Month)
    case unavailable(UnavailableReason)

    public struct MonthID: Hashable, Codable, Comparable, Sendable {
        public let year: Int
        public let month: Int

        public init?(year: Int, month: Int) {
            guard (2000...9999).contains(year), (1...12).contains(month) else { return nil }
            self.year = year
            self.month = month
        }

        init?(wireValue: String) {
            guard wireValue.count == 6, wireValue.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let year = Int(wireValue.prefix(4)), let month = Int(wireValue.suffix(2)) else {
                return nil
            }
            self.init(year: year, month: month)
        }

        var wireValue: String { String(format: "%04d%02d", year, month) }

        public static func < (lhs: MonthID, rhs: MonthID) -> Bool { (lhs.year, lhs.month) < (rhs.year, rhs.month) }
    }

    public struct SourceKind: RawRepresentable, Hashable, Codable, Sendable {
        public let rawValue: String

        public init(rawValue: String) {
            self.rawValue = rawValue
        }

        public static let dailyActivity = SourceKind(rawValue: "daily_activity_rewards")
        public static let growth = SourceKind(rawValue: "growth_rewards")
        public static let shiyu = SourceKind(rawValue: "shiyu_rewards")
        public static let mail = SourceKind(rawValue: "mail_rewards")
        public static let hollow = SourceKind(rawValue: "hollow_rewards")
        public static let events = SourceKind(rawValue: "event_rewards")
        public static let other = SourceKind(rawValue: "other_rewards")
    }

    public struct Source: Hashable, Codable, Sendable {
        public let kind: SourceKind
        public let amount: Int
        public let percent: Double

        public init(kind: SourceKind, amount: Int, percent: Double) {
            self.kind = kind
            self.amount = amount
            self.percent = percent
        }
    }

    public struct Month: Hashable, Codable, Sendable {
        public let month: MonthID
        public let polychromes: Int
        public let masterTapes: Int?
        public let boopons: Int?
        public let sources: [Source]
        public let availableMonths: [MonthID]

        public init(month: MonthID, polychromes: Int, masterTapes: Int?, boopons: Int?, sources: [Source],
                    availableMonths: [MonthID]) {
            self.month = month
            self.polychromes = polychromes
            self.masterTapes = masterTapes
            self.boopons = boopons
            self.sources = sources
            self.availableMonths = availableMonths
        }
    }

    public enum UnavailableReason: Hashable, Codable, Sendable {
        case request(HoYoLABError)
        case notOffered(retcode: Int)
        case noData
    }
}
