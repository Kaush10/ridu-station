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
        let critCap = base?.overcaps.first { $0.stat == .critRate } ?? .critRate
        return AgentBuildProfile(
            roleClass: role, substatWeights: weights, slotFour: four, slotFive: five, slotSix: six,
            preferredFourPiece: preferredFourPiece ?? base?.preferredFourPiece ?? [],
            preferredTwoPiece: preferredTwoPiece ?? base?.preferredTwoPiece ?? [],
            coreStats: coreStats, kitRequirements: requirements,
            overcaps: specialty != .armorer && !hasOver100CritTarget && (weights[.critRate] ?? 0) > 0 ? [critCap] : [])
    }
}

extension AgentBuildProfileOverride {
    private enum CodingKeys: String, CodingKey {
        case roleClass, substatWeights, slotFour, slotFive, slotSix
        case preferredFourPiece, preferredTwoPiece, coreStats, kitRequirements
    }

    private struct ForwardMainStatRule: Decodable {
        let rule: AgentBuildProfile.MainStatRule?

        private enum Keys: String, CodingKey { case optimal, allowed }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            let optimal = try c.knownSet(StatKind.self, forKey: .optimal)
            let allowed = try c.knownSet(StatKind.self, forKey: .allowed)
            rule = AgentBuildProfile.MainStatRule(optimal: optimal, allowed: allowed)
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        roleClass = try c.knownValue(RoleClass.self, forKey: .roleClass)
        if let rawWeights = try c.decodeIfPresent([String: Double].self, forKey: .substatWeights) {
            var known: [StatKind: Double] = [:]
            for (name, weight) in rawWeights {
                if let stat = StatKind(rawValue: name) { known[stat] = weight }
            }
            substatWeights = known.isEmpty ? nil : known
        } else {
            substatWeights = nil
        }
        slotFour = (try? c.decodeIfPresent(ForwardMainStatRule.self, forKey: .slotFour))?.rule
        slotFive = (try? c.decodeIfPresent(ForwardMainStatRule.self, forKey: .slotFive))?.rule
        slotSix = (try? c.decodeIfPresent(ForwardMainStatRule.self, forKey: .slotSix))?.rule
        preferredFourPiece = try c.decodeIfPresent(Set<Int>.self, forKey: .preferredFourPiece)
        preferredTwoPiece = try c.decodeIfPresent(Set<Int>.self, forKey: .preferredTwoPiece)
        if let rawCore = try c.decodeIfPresent([String].self, forKey: .coreStats) {
            let known = rawCore.compactMap(StatKind.init(rawValue:))
            coreStats = (rawCore.isEmpty || !known.isEmpty) ? known : nil
        } else {
            coreStats = nil
        }
        if c.contains(.kitRequirements), try !c.decodeNil(forKey: .kitRequirements) {
            var unkeyed = try c.nestedUnkeyedContainer(forKey: .kitRequirements)
            let wasEmpty = unkeyed.isAtEnd
            let decoded = unkeyed.decodeLossyElements(of: KitRequirement.self)
            kitRequirements = (wasEmpty || !decoded.isEmpty) ? decoded : nil
        } else {
            kitRequirements = nil
        }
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
