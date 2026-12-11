import Foundation
import StationCore
import StationDesignKit

public struct WEngineInspectBoard: Hashable, Sendable {
    public struct Wearer: Hashable, Identifiable, Sendable {
        public let id: AgentID
        public let name: String
        public let attribute: Attribute?
        public let art: URL?
        public let level: Int
        public let refinement: Int
    }

    public let id: Int?
    public let name: String
    public let rarity: Rarity?
    public let specialty: Specialty?
    public let icon: URL?
    public let signatureAgentName: String?
    let signatureArt: URL?
    let signatureOnRoster: Bool
    let catalogEngine: CatalogWEngine?
    let refinementRows: [WEngineCodexEntry.RefinementRow]
    let flavor: WikiLore?
    let lore: WikiLore?
    public let baseATK: ClosedRange<Int>?
    public let secondaryStat: WEngineCodexEntry.SecondaryStat?
    public let passiveName: String?
    public let passives: [WEngineRefinement: WEngineCodexEntry.Passive]
    public let wearers: [Wearer]
    public let offlineSavedAt: Date?
    public let isLoading: Bool

    public init(_ inputs: PublicInputs, id: Int?, name: String) {
        let catalog = inputs.catalog
        let companion = inputs.companion
        let entry = companion.wEngine(id: id, name: name)
        let catalogEngine = id.flatMap(catalog.wEngine)
            ?? catalog.wEngines.first { CodexKey.normalize($0.name) == CodexKey.normalize(name) }
        let resolvedID = entry?.id ?? catalogEngine?.id ?? id

        self.id = resolvedID
        self.name = entry?.name ?? catalogEngine?.name ?? name
        self.rarity = entry?.rarity ?? catalogEngine?.rarity
        self.specialty = entry?.specialty ?? catalogEngine?.specialty
        self.icon = inputs.remoteArt ? (entry?.iconURL ?? catalogEngine?.icon) : nil
        let signature = catalogEngine?.signatureAgent.flatMap(catalog.agent)
        self.signatureAgentName = signature?.name
        self.signatureArt = inputs.remoteArt ? signature?.circleIcon : nil
        self.signatureOnRoster = signature.map { artist in
            inputs.roster?.agents?.value.contains { $0.id == artist.id } == true
        } ?? false
        self.catalogEngine = inputs.remoteArt ? catalogEngine : nil
        self.refinementRows = entry?.refinementRows ?? []
        self.flavor = entry?.flavor
        self.lore = entry?.lore
        self.baseATK = entry?.baseATK
        self.secondaryStat = entry?.secondaryStat
        self.passiveName = entry?.passiveName
        self.passives = entry?.passives ?? [:]

        let roster = inputs.roster ?? AgentRoster()
        let wearerIDs: [AgentID] = if let entry {
            entry.equippedBy(in: roster)
        } else if let resolvedID {
            roster.builtAgents.filter { roster.build(of: $0)?.value.engine?.id == resolvedID }
        } else {
            []
        }
        self.wearers = wearerIDs.map { agentID in
            let known = catalog.agent(agentID)
            let build = roster.build(of: agentID)?.value
            return Wearer(
                id: agentID,
                name: known?.name ?? roster.agents?.value.first(where: { $0.id == agentID })?.name ?? "Agent \(agentID.rawValue)",
                attribute: known?.attribute,
                art: inputs.remoteArt ? known?.circleIcon : nil,
                level: build?.engine?.level ?? 60,
                refinement: build?.engine?.refinement ?? 1
            )
        }
        let loadKey = id.map { "id:\($0)" } ?? "name:\(CodexKey.normalize(name))"
        self.isLoading = companion.loadingWEngineKeys.contains(loadKey)
        let isOffline = inputs.isOffline || companion.isOffline
        self.offlineSavedAt = isOffline ? entry?.savedAt : nil
    }

    public func passive(for refinement: WEngineRefinement) -> WEngineCodexEntry.Passive? {
        passives[refinement] ?? passives[.r1]
    }
}
