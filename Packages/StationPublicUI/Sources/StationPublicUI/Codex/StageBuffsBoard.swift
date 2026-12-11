import Foundation
import StationCore
import StationDesignKit

public struct StageBuffsBoard: Hashable, Sendable {
    public struct Item: Hashable, Identifiable, Sendable {
        public let id: String
        public let name: String
        public let mechanic: StructuredMechanic
        public let iconURL: URL?

        var suggestedSpecialty: Specialty? {
            guard let phrase = mechanic.text.firstMatch(of: /(?i)\b(Attack|Stun|Anomaly|Support|Defense|Rupture|Armorer)\s+specialty\b/)
            else { return nil }
            return CodexStyle.filterSpecialties.first { $0.rawValue.caseInsensitiveCompare(phrase.1) == .orderedSame }
        }
    }

    let window: DateInterval?
    let isLoading: Bool
    public let cycleID: String?
    public let buffs: [Item]
    public let offlineSavedAt: Date?

    public init(_ inputs: PublicInputs, cycleId: String? = nil) {
        let companion = inputs.companion
        let brief = companion.assaultBrief(cycleId: cycleId)
        self.window = brief.map { DateInterval(start: $0.startsAt, end: $0.endsAt) }
        self.isLoading = companion.isLoadingCycle
        self.cycleID = brief?.cycleId ?? cycleId
        if let brief, !brief.selectableBuffs.isEmpty {
            self.buffs = brief.selectableBuffs.enumerated().map { index, buff in
                Item(id: "wiki-\(index)-\(buff.name)", name: buff.name, mechanic: buff.description,
                     iconURL: inputs.remoteArt ? buff.iconURL : nil)
            }
        } else {
            let latest = inputs.uid.flatMap { inputs.archive.endgame.assaultCycles(of: $0).first?.cycle }
            var seen: Set<String> = []
            let fallback = ((latest?.runs ?? []) + (latest?.hardChallenges ?? []))
                .flatMap(\.buffs)
                .filter { seen.insert($0.name).inserted }
            self.buffs = fallback.enumerated().map { index, buff in
                Item(id: "run-\(index)-\(buff.name)", name: buff.name,
                     mechanic: WikiTemplateParser.structured(buff.text),
                     iconURL: inputs.remoteArt ? buff.icon : nil)
            }
        }
        let isOffline = inputs.isOffline || companion.isOffline
        self.offlineSavedAt = isOffline ? brief?.savedAt : nil
    }
}
