import Foundation

protocol StoreEndgameCycle: Hashable, Codable, Sendable {
    var id: Int { get }
    var opens: Date { get }
}

extension ShiyuCycle: StoreEndgameCycle {}
extension AssaultCycle: StoreEndgameCycle {}

public struct EndgameArchive: Hashable, Codable, Sendable {
    public enum Availability: String, Hashable, Sendable {
        case onThisPhoneOnly
        case onThisPhoneAndHoYoLAB
    }

    public struct Listed<Cycle: Hashable & Sendable>: Hashable, Sendable {
        public let cycle: Cycle
        public let readAt: Date
        /// When this phone first read the cycle; archives from before Wave 3 only know the latest read.
        public let firstReadAt: Date
        public let availability: Availability
    }

    struct Ledger<Cycle: StoreEndgameCycle>: Hashable, Codable, Sendable {
        struct Entry: Hashable, Codable, Sendable {
            let cycle: Cycle
            let readAt: Date
            var firstReadAt: Date?

            var firstRead: Date { firstReadAt ?? readAt }
        }

        struct LatestRead: Hashable, Codable, Sendable {
            let cycleIDs: Set<Int>
            let readAt: Date
        }

        var entries: [Int: Entry] = [:]
        var latestRead: LatestRead?

        mutating func record(_ cycles: [Cycle], readAt: Date) {
            for cycle in cycles {
                keep(Entry(cycle: cycle, readAt: readAt, firstReadAt: readAt))
            }
            guard latestRead.map({ readAt >= $0.readAt }) ?? true else { return }
            latestRead = LatestRead(cycleIDs: Set(cycles.map(\.id)), readAt: readAt)
        }

        var listed: [Listed<Cycle>] {
            entries.values
                .sorted { ($0.cycle.opens, $0.cycle.id) > ($1.cycle.opens, $1.cycle.id) }
                .map { entry in
                    Listed(cycle: entry.cycle, readAt: entry.readAt, firstReadAt: entry.firstRead,
                           availability: latestRead?.cycleIDs.contains(entry.cycle.id) == true
                               ? .onThisPhoneAndHoYoLAB : .onThisPhoneOnly)
                }
        }

        func merging(_ other: Ledger) -> Ledger {
            var merged = self
            for entry in other.entries.values {
                merged.keep(entry)
            }
            if let incoming = other.latestRead, merged.latestRead.map({ incoming.readAt > $0.readAt }) ?? true {
                merged.latestRead = incoming
            }
            return merged
        }

        private mutating func keep(_ entry: Entry) {
            guard let kept = entries[entry.cycle.id] else {
                entries[entry.cycle.id] = entry
                return
            }
            var newer = entry.readAt >= kept.readAt ? entry : kept
            newer.firstReadAt = min(entry.firstRead, kept.firstRead)
            entries[entry.cycle.id] = newer
        }
    }

    private var shiyu: [GameUID: Ledger<ShiyuCycle>]
    private var assault: [GameUID: Ledger<AssaultCycle>]

    public init() {
        shiyu = [:]
        assault = [:]
    }

    public mutating func recordShiyuRead(_ cycles: [ShiyuCycle], for uid: GameUID, readAt: Date) {
        shiyu[uid, default: Ledger()].record(cycles, readAt: readAt)
    }

    public mutating func recordAssaultRead(_ cycles: [AssaultCycle], for uid: GameUID, readAt: Date) {
        assault[uid, default: Ledger()].record(cycles, readAt: readAt)
    }

    public func shiyuCycles(of uid: GameUID) -> [Listed<ShiyuCycle>] { shiyu[uid]?.listed ?? [] }

    public func assaultCycles(of uid: GameUID) -> [Listed<AssaultCycle>] { assault[uid]?.listed ?? [] }

    func merging(_ other: EndgameArchive) -> EndgameArchive {
        var merged = self
        merged.shiyu.merge(other.shiyu) { $0.merging($1) }
        merged.assault.merge(other.assault) { $0.merging($1) }
        return merged
    }
}
