import Foundation

public struct PullTarget: Hashable, Codable, Sendable, CustomStringConvertible {
    public enum Copy: Hashable, Codable, Sendable {
        case mindscape(Int)
        case wEngine(refinement: Int)
    }

    public static let mindscapes = 0...6
    public static let refinements = 1...5

    public let agent: AgentID
    public let copy: Copy

    public init?(agent: AgentID, copy: Copy) {
        switch copy {
        case .mindscape(let level): guard Self.mindscapes.contains(level) else { return nil }
        case .wEngine(let refinement): guard Self.refinements.contains(refinement) else { return nil }
        }
        self.agent = agent
        self.copy = copy
    }

    public var channel: SignalChannel {
        switch copy {
        case .mindscape: .exclusive
        case .wEngine: .wEngine
        }
    }

    public var description: String {
        switch copy {
        case .mindscape(let level): "M\(level)"
        case .wEngine(let refinement): "W\(refinement)"
        }
    }
}

public struct TargetPlan: Hashable, Codable, Sendable, CustomStringConvertible {
    public let agent: AgentID
    public let mindscape: Int?
    public let refinement: Int?

    public init?(agent: AgentID, _ text: String) {
        let pattern = /^(?:M([0-6]))?(?:W([1-5]))?$/
        guard let match = text.uppercased().wholeMatch(of: pattern), match.1 != nil || match.2 != nil else {
            return nil
        }
        self.agent = agent
        mindscape = match.1.flatMap { Int($0) }
        refinement = match.2.flatMap { Int($0) }
    }

    public var targets: [PullTarget] {
        let copies = (mindscape.map { Array(0...$0) } ?? []).map(PullTarget.Copy.mindscape)
            + (refinement.map { Array(1...$0) } ?? []).map { PullTarget.Copy.wEngine(refinement: $0) }
        return copies.compactMap { PullTarget(agent: agent, copy: $0) }
    }

    public var description: String {
        (mindscape.map { "M\($0)" } ?? "") + (refinement.map { "W\($0)" } ?? "")
    }
}
