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
        if let entry, !entry.twoPiece.text.isEmpty {
            self.twoPiece = entry.twoPiece
        } else {
            self.twoPiece = WikiTemplateParser.structured(catalogSet?.twoPiece.text ?? "")
        }
        if let entry, !entry.fourPiece.text.isEmpty {
            self.fourPiece = entry.fourPiece
        } else {
            self.fourPiece = WikiTemplateParser.structured(catalogSet?.fourPiece ?? "")
        }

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

    struct MemoInput: Equatable {
        let id: Int?
        let name: String
        let roster: AgentRoster
        let entry: DriveDiscCodexEntry?
        let isLoading: Bool
        let catalog: PublicCatalog
        let remoteArt: Bool
    }

    @MainActor final class Memo {
        private var live = StationLiveMemo<MemoInput, DriveDiscInspectBoard>()

        func value(for inputs: PublicInputs, id: Int?, name: String) -> DriveDiscInspectBoard {
            let loadKey = id.map { "id:\($0)" } ?? "name:\(CodexKey.normalize(name))"
            let input = MemoInput(
                id: id, name: name, roster: inputs.roster ?? AgentRoster(),
                entry: inputs.companion.driveDisc(id: id, name: name),
                isLoading: inputs.companion.loadingDriveDiscKeys.contains(loadKey),
                catalog: inputs.catalog, remoteArt: inputs.remoteArt
            )
            return live.value(for: input) {
                DriveDiscInspectBoard(inputs, id: id, name: name)
            }
        }
    }
}

/// Keep the order from the first page turn, even if a roster refresh finishes mid-swipe.
struct DriveDiscDeck {
    let sets: [DiscSet]
    let wornOnly: Bool

    struct MemoInput: Equatable {
        let startingAt: Int?
        let roster: AgentRoster
        let catalog: PublicCatalog
    }

    @MainActor final class Memo {
        private var live = StationLiveMemo<MemoInput, DriveDiscDeck>()

        func value(for inputs: PublicInputs, startingAt id: Int?) -> DriveDiscDeck {
            let input = MemoInput(startingAt: id, roster: inputs.roster ?? AgentRoster(), catalog: inputs.catalog)
            return live.value(for: input) {
                DriveDiscDeck(inputs, startingAt: id)
            }
        }
    }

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
