import Foundation
import StationCore

public struct BangbooBoard: Hashable, Sendable {
    public let bangboo: AgentsBoard.Bangboo
    public let attribute: Attribute?
    /// Owned agents of the Bangboo's attribute, best graded first.
    public let partners: [AgentsBoard.Agent]

    public init?(_ inputs: PublicInputs, bangboo id: Int, profiles: AgentBuildProfiles = .standard) {
        let roster = AgentsBoard(inputs, profiles: profiles)
        guard let bangboo = roster.bangboos.first(where: { $0.id == id }) else { return nil }
        let attribute = inputs.catalog.bangboos.first { $0.id == id }?.attribute
        self.bangboo = bangboo
        self.attribute = attribute
        partners = attribute.map { attribute in
            roster.agents.filter { $0.attribute == attribute }.sorted {
                ($0.report?.score ?? -1, $0.level, $0.id.rawValue) > ($1.report?.score ?? -1, $1.level, $1.id.rawValue)
            }
        } ?? []
    }
}
