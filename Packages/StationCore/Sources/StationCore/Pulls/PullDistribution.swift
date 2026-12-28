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
        // The final loss-and-guarantee path can be smaller than the rounding tolerance.
        if confidence >= 1 { return maxPulls }
        var cumulative = 0.0
        for (pulls, probability) in probabilities.enumerated() {
            cumulative += probability
            if cumulative >= Self.threshold(for: confidence) { return pulls }
        }
        return maxPulls
    }

    func convolved(with other: PullDistribution) -> PullDistribution {
        let aCount = probabilities.count
        let bCount = other.probabilities.count
        var result = [Double](repeating: 0, count: aCount + bCount - 1)
        probabilities.withUnsafeBufferPointer { aBuf in
            other.probabilities.withUnsafeBufferPointer { bBuf in
                result.withUnsafeMutableBufferPointer { rBuf in
                    guard let aPtr = aBuf.baseAddress, let bPtr = bBuf.baseAddress, let rPtr = rBuf.baseAddress else {
                        return
                    }
                    var bLo = 0
                    while bLo < bCount && bPtr[bLo] == 0 { bLo &+= 1 }
                    guard bLo < bCount else { return }
                    var bHi = bCount &- 1
                    while bHi > bLo && bPtr[bHi] == 0 { bHi &-= 1 }

                    var i = 0
                    while i < aCount {
                        let a = aPtr[i]
                        if a != 0 {
                            let aVec = SIMD4<Double>(repeating: a)
                            var j = bLo
                            let jLimit4 = bHi &- 3
                            while j <= jLimit4 {
                                let bVec = UnsafeRawPointer(bPtr + j).loadUnaligned(as: SIMD4<Double>.self)
                                let dst = UnsafeMutableRawPointer(rPtr + (i &+ j))
                                let cur = dst.loadUnaligned(as: SIMD4<Double>.self)
                                dst.storeBytes(of: cur.addingProduct(aVec, bVec), as: SIMD4<Double>.self)
                                j &+= 4
                            }
                            while j <= bHi {
                                rPtr[i &+ j] += a * bPtr[j]
                                j &+= 1
                            }
                        }
                        i &+= 1
                    }
                }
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

    static func threshold(for confidence: Double) -> Double {
        confidence - confidence * tolerance
    }
}

private extension Array where Element == Double {
    subscript(safe index: Int) -> Double { indices.contains(index) ? self[index] : 0 }
}
