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
        let slots: [DiscSlot]
        let level: Int?
        let mindscape: Int?
    }

    public let id: Int?
    public let name: String
    public let icon: URL?
    public let domain: DiscSet.CleanupDomain?
    public let domainSets: [DiscSet]
    public let partner: DiscSet?
    let twoPieceStat: StatAmount?
    let flavor: WikiLore?
    let partitions: [DriveDiscCodexEntry.Partition]
    let hasWikiText: Bool
    public let twoPiece: StructuredMechanic
    public let fourPiece: StructuredMechanic
    public let wearers: [Wearer]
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
        self.icon = inputs.remoteArt ? (catalogSet.map { CodexArtwork.discFace(for: $0, detail: entry) } ?? entry?.iconURL) : nil
        self.twoPieceStat = entry?.twoPieceStat ?? catalogSet?.twoPiece.stat
        self.flavor = entry?.flavor
        self.partitions = entry?.partitions ?? []
        self.hasWikiText = entry?.savedAt != nil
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
        self.wearers = resolvedID.map { setID in
            CodexInventory.discSetWearers(for: setID, in: roster).map { wearer in
                let agentID = wearer.agentID
                let known = catalog.agent(agentID)
                let build = roster.build(of: agentID)?.value
                return Wearer(
                    id: agentID,
                    name: known?.name ?? roster.agents?.value.first(where: { $0.id == agentID })?.name ?? "Agent \(agentID.rawValue)",
                    attribute: known?.attribute,
                    art: inputs.remoteArt ? known?.circleIcon : nil,
                    pieces: wearer.pieceCount,
                    slots: build?.discs.filter { $0.setID == setID }.map(\.slot) ?? [],
                    level: build?.level,
                    mindscape: build?.mindscape
                )
            }
        } ?? []
        let loadKey = id.map { "id:\($0)" } ?? "name:\(CodexKey.normalize(name))"
        self.isLoading = companion.loadingDriveDiscKeys.contains(loadKey)
    }

    public var domainChipLabel: String? {
        domain.map { "\($0.rawValue) · Area Patrol · 60" }
    }
}

/// Keep the order from the first page turn, even if a roster refresh finishes mid-swipe.
struct DriveDiscDeck {
    let sets: [DiscSet]
    let wornOnly: Bool

    init(_ inputs: PublicInputs, startingAt id: Int?) {
        let roster = inputs.roster ?? AgentRoster()
        var wearers: [Int: Int] = [:]
        for build in roster.preferredBuilds {
            var pieces: [Int: Int] = [:]
            for disc in build.discs {
                pieces[disc.setID, default: 0] += 1
                if pieces[disc.setID] == 2 { wearers[disc.setID, default: 0] += 1 }
            }
        }
        let counts = inputs.catalog.discSets.map { ($0, wearers[$0.id, default: 0]) }
        let worn = counts.filter { $0.1 > 0 }
        wornOnly = worn.contains { $0.0.id == id }
        sets = (wornOnly ? worn : counts).sorted { a, b in
            a.1 == b.1 ? a.0.name.localizedStandardCompare(b.0.name) == .orderedAscending : a.1 > b.1
        }.map(\.0)
    }

    /// A paired set outside the equipped list opens the whole catalog, preserving the way back.
    func including(_ partner: DiscSet, in inputs: PublicInputs) -> Self {
        sets.contains { $0.id == partner.id } ? self : Self(inputs, startingAt: nil)
    }
}
