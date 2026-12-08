import Foundation

/// Omitted fields inherit the offline profile. Arrays and maps replace the corresponding field when supplied.
public struct AgentBuildProfileOverride: Hashable, Codable, Sendable {
    public var roleClass: RoleClass?
    public var substatWeights: [StatKind: Double]?
    public var slotFour: AgentBuildProfile.MainStatRule?
    public var slotFive: AgentBuildProfile.MainStatRule?
    public var slotSix: AgentBuildProfile.MainStatRule?
    public var preferredFourPiece: Set<Int>?
    public var preferredTwoPiece: Set<Int>?
    public var coreStats: [StatKind]?
    public var kitRequirements: [KitRequirement]?

    public init(roleClass: RoleClass? = nil, substatWeights: [StatKind: Double]? = nil,
                slotFour: AgentBuildProfile.MainStatRule? = nil, slotFive: AgentBuildProfile.MainStatRule? = nil,
                slotSix: AgentBuildProfile.MainStatRule? = nil, preferredFourPiece: Set<Int>? = nil,
                preferredTwoPiece: Set<Int>? = nil, coreStats: [StatKind]? = nil,
                kitRequirements: [KitRequirement]? = nil) {
        self.roleClass = roleClass
        self.substatWeights = substatWeights
        self.slotFour = slotFour
        self.slotFive = slotFive
        self.slotSix = slotSix
        self.preferredFourPiece = preferredFourPiece
        self.preferredTwoPiece = preferredTwoPiece
        self.coreStats = coreStats
        self.kitRequirements = kitRequirements
    }

    func profile(over base: AgentBuildProfile?, specialty: Specialty) -> AgentBuildProfile? {
        guard let role = roleClass ?? base?.roleClass, let weights = substatWeights ?? base?.substatWeights,
              let four = slotFour ?? base?.slotFour, let five = slotFive ?? base?.slotFive,
              let six = slotSix ?? base?.slotSix, let coreStats = coreStats ?? base?.coreStats
        else { return nil }
        let requirements = kitRequirements ?? base?.kitRequirements ?? []
        let hasOver100CritTarget = requirements.contains { $0.stat == .critRate && $0.target > 100 }
        return AgentBuildProfile(
            roleClass: role, substatWeights: weights, slotFour: four, slotFive: five, slotSix: six,
            preferredFourPiece: preferredFourPiece ?? base?.preferredFourPiece ?? [],
            preferredTwoPiece: preferredTwoPiece ?? base?.preferredTwoPiece ?? [],
            coreStats: coreStats, kitRequirements: requirements,
            overcaps: specialty != .armorer && !hasOver100CritTarget && (weights[.critRate] ?? 0) > 0 ? [.critRate] : [])
    }
}

struct CatalogBuildProfileOverrides: Decodable {
    let rows: [AgentID: AgentBuildProfileOverride]

    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { Int(stringValue) }

        init(stringValue: String) { self.stringValue = stringValue }
        init(intValue: Int) { stringValue = String(intValue) }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: Key.self)
        var rows: [AgentID: AgentBuildProfileOverride] = [:]
        for key in container.allKeys {
            guard let id = key.intValue, key.stringValue == String(id),
                  let row = try? container.decode(AgentBuildProfileOverride.self, forKey: key)
            else { continue }
            rows[AgentID(id)] = row
        }
        self.rows = rows
    }
}
