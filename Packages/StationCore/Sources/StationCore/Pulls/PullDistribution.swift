import Foundation

public struct PullDistribution: Hashable, Sendable {
    public let probabilities: [Double]

    init(probabilities: [Double]) {
        self.probabilities = probabilities
    }

    static let certainNow = PullDistribution(probabilities: [1])

    public var maxPulls: Int { probabilities.count - 1 }

    public var expectedPulls: Double {
        probabilities.enumerated().reduce(0) { $0 + Double($1.offset) * $1.element }
    }

    public func probability(within pulls: Int) -> Double {
        guard pulls >= 0 else { return 0 }
        guard pulls < maxPulls else { return 1 }
        return min(1, probabilities.prefix(pulls + 1).reduce(0, +))
    }

    public func pullsNeeded(confidence: Double) -> Int {
        var cumulative = 0.0
        for (pulls, probability) in probabilities.enumerated() {
            cumulative += probability
            if cumulative >= confidence - Self.tolerance { return pulls }
        }
        return maxPulls
    }

    func convolved(with other: PullDistribution) -> PullDistribution {
        var result = [Double](repeating: 0, count: probabilities.count + other.probabilities.count - 1)
        for (i, a) in probabilities.enumerated() where a != 0 {
            for (j, b) in other.probabilities.enumerated() {
                result[i + j] += a * b
            }
        }
        return PullDistribution(probabilities: result)
    }

    func blended(_ weight: Double, with other: PullDistribution) -> PullDistribution {
        let count = max(probabilities.count, other.probabilities.count)
        let mixed = (0..<count).map { index in
            weight * probabilities[safe: index] + (1 - weight) * other.probabilities[safe: index]
        }
        return PullDistribution(probabilities: mixed)
    }

    static let tolerance = 1e-12
}

private extension Array where Element == Double {
    subscript(safe index: Int) -> Double { indices.contains(index) ? self[index] : 0 }
}
