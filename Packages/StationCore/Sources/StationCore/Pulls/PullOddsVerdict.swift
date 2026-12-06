public enum PullOddsTone: String, Codable, Hashable, Sendable {
    case crimson
    case amber
    case green
}

public struct PullOddsVerdict: Hashable, Sendable {
    public let tone: PullOddsTone
    public let headline: String

    public static func evaluate(probability: Double, atPulls pulls: Int, hardCapPulls: Int) -> Self {
        if pulls >= hardCapPulls, probability >= 1 - PullDistribution.tolerance {
            return Self(tone: .green, headline: "Guaranteed — even at worst luck.")
        }
        switch probability {
        case 0.90...: return Self(tone: .green, headline: "Nearly locked in.")
        case 0.75...: return Self(tone: .green, headline: "Solid odds — favored to land.")
        case 0.63...: return Self(tone: .amber, headline: "Leaning your way, not safe yet.")
        case 0.50...: return Self(tone: .amber, headline: "Basically a coin flip.")
        case 0.40...: return Self(tone: .amber, headline: "Just short of a coin flip.")
        case 0.15...: return Self(tone: .crimson, headline: "Long shot — needs an early hit.")
        default: return Self(tone: .crimson, headline: "Needs serious luck.")
        }
    }
}
