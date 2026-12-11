import Foundation
import StationCore
import StationDesignKit

public struct DriveDiscInspectBoard: Hashable, Sendable {
    public struct Wearer: Hashable, Identifiable, Sendable {
        public let id: AgentID
        public let name: String
        public let attribute: Attribute?
        public let art: URL?
        public let pieces: Int
    }

    public let id: Int?
    public let name: String
    public let icon: URL?
    public let domain: DiscSet.CleanupDomain?
    public let domainSets: [DiscSet]
    public let partner: DiscSet?
    public let twoPiece: StructuredMechanic
    public let fourPiece: StructuredMechanic
    public let wearers: [Wearer]
    public let offlineSavedAt: Date?
    public let isLoading: Bool

    public init(_ inputs: PublicInputs, id: Int?, name: String) {
        let catalog = inputs.catalog
        let companion = inputs.companion
        let entry = companion.driveDisc(id: id, name: name)
        let catalogSet = id.flatMap(catalog.discSet)
            ?? catalog.discSets.first { CodexKey.normalize($0.name) == CodexKey.normalize(name) }
        let resolvedID = entry?.id ?? catalogSet?.id ?? id
        let resolvedDomain = entry?.domain ?? catalogSet?.routineCleanup

        self.id = resolvedID
        self.name = entry?.name ?? catalogSet?.name ?? name
        self.icon = inputs.remoteArt ? entry?.iconURL : nil
        self.domain = resolvedDomain
        let setsInDomain = resolvedDomain.map { catalog.discSets(in: $0) } ?? []
        self.domainSets = setsInDomain
        self.partner = resolvedID.flatMap { setID in
            setsInDomain.first { $0.id != setID } ?? catalog.partner(of: setID)
        }
        let fallbackTwo = WikiTemplateParser.structured(catalogSet?.twoPiece.text ?? "")
        let fallbackFour = WikiTemplateParser.structured(catalogSet?.fourPiece ?? "")
        self.twoPiece = entry.flatMap { $0.twoPiece.text.isEmpty ? nil : $0.twoPiece } ?? fallbackTwo
        self.fourPiece = entry.flatMap { $0.fourPiece.text.isEmpty ? nil : $0.fourPiece } ?? fallbackFour

        let roster = inputs.roster ?? AgentRoster()
        let wearerIDs: [AgentID] = if let entry {
            entry.equippedBy(in: roster)
        } else if let resolvedID {
            roster.builtAgents.filter { agent in
                roster.build(of: agent)?.value.discs.contains { $0.setID == resolvedID } == true
            }
        } else {
            []
        }
        self.wearers = wearerIDs.map { agentID in
            let known = catalog.agent(agentID)
            let count = resolvedID.map { setID in
                roster.build(of: agentID)?.value.discs.count { $0.setID == setID } ?? 0
            } ?? 0
            return Wearer(
                id: agentID,
                name: known?.name ?? roster.agents?.value.first(where: { $0.id == agentID })?.name ?? "Agent \(agentID.rawValue)",
                attribute: known?.attribute,
                art: inputs.remoteArt ? known?.portrait : nil,
                pieces: count
            )
        }
        let loadKey = id.map { "id:\($0)" } ?? "name:\(CodexKey.normalize(name))"
        self.isLoading = companion.loadingDriveDiscKeys.contains(loadKey)
        let isOffline = inputs.isOffline || companion.isOffline
        self.offlineSavedAt = isOffline ? entry?.savedAt : nil
    }

    public var domainChipLabel: String? {
        domain.map { "\($0.rawValue) · Area Patrol · 60" }
    }
}
