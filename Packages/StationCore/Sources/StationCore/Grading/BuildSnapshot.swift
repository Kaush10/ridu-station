import CryptoKit
import Foundation

public struct BuildSnapshot: Hashable, Codable, Sendable {
    public struct Numbers: Hashable, Codable, Sendable {
        public let effectiveRolls: Double
        public let calibratedCeiling: Double
        public let score: Double
        public let tier: BuildGrade.Tier
        public let precision: RollPrecision

        init(_ report: BuildGrade.Report) {
            effectiveRolls = report.effectiveRolls
            calibratedCeiling = report.calibratedCeiling
            score = report.score
            tier = report.tier
            precision = report.precision
        }
    }

    public let agentID: AgentID
    public let takenAt: Date
    public let contentHash: String
    public let numbers: Numbers?
    /// The build as read; nil in archives written before Wave 3, whose diffs then show only the numbers.
    public let build: AgentBuild?

    public init(build: AgentBuild, grade: BuildGrade, takenAt: Date) {
        agentID = build.agentID
        self.takenAt = takenAt
        contentHash = Self.contentHash(of: build)
        numbers = grade.report.map(Numbers.init)
        self.build = build
    }

    public static func contentHash(of build: AgentBuild) -> String {
        let digest = SHA256.hash(data: Data(canonicalText(of: build).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func canonicalText(of build: AgentBuild) -> String {
        let engine = build.engine.map { engine in
            "engine \(engine.id) \(engine.rarity?.rawValue ?? "-") \(engine.level) \(engine.modification) "
                + "\(engine.refinement)"
        } ?? "engine -"
        let discs = build.discs.map(canonicalText(of:))
        let skills = "skills " + build.skills.sorted { $0.key.rawValue < $1.key.rawValue }
            .map { "\($0.key.rawValue):\($0.value)" }.joined(separator: " ")
        return ([engine] + discs + [skills]).joined(separator: "\n")
    }

    static func canonicalText(of disc: DriveDisc) -> String {
        let subs = disc.subs.map(\.amount).sorted { $0.stat.rawValue < $1.stat.rawValue }.map(token)
        return (["disc \(disc.slot.rawValue) \(disc.setID) \(disc.rarity?.rawValue ?? "-") \(disc.level)",
                 token(disc.main)] + subs).joined(separator: " ")
    }

    private static func token(_ amount: StatAmount) -> String {
        let stat = amount.stat.rawValue
        if let scaled = Int64(exactly: (amount.value * 10_000).rounded()) {
            return "\(stat):\(scaled)"
        }
        if amount.value.isNaN { return "\(stat):nan" }
        // Scaling can turn a finite value into infinity, so preserve the original bits.
        return "\(stat):0x\(String(amount.value.bitPattern, radix: 16))"
    }
}
