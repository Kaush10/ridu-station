import Foundation

public struct EndgameScanRecord: Hashable, Codable, Sendable {
    public struct Cycle: Hashable, Codable, Sendable {
        public enum Kind: String, Codable, Sendable {
            case deadlyAssault, shiyu
        }

        public let kind: Kind
        public let id: String
        public let patch: String?
        public let frontier: Int?
    }

    public enum Mode: String, Codable, Sendable {
        case ranked, creative
    }

    public struct Room: Hashable, Codable, Sendable {
        public let id: String
        public let bossID: String
        public let bossName: String
        public let pins: Set<AgentID>
        public let shortName: String?
        public let profile: BossMatchupProfile?

        public init(id: String, bossID: String? = nil, bossName: String, pins: Set<AgentID>,
                    shortName: String? = nil, profile: BossMatchupProfile? = nil) {
            self.id = id
            self.bossID = bossID ?? TeamCombatCatalog.bossKey(bossName)
            self.bossName = bossName
            self.pins = pins
            self.shortName = shortName
            self.profile = profile
        }
    }

    public struct Team: Hashable, Codable, Sendable {
        public let encounterID: String
        public let agents: [AgentID]
    }

    public struct Option: Hashable, Codable, Sendable {
        public let rank: Int
        public let teams: [Team]
        public let grade: TeamScoreBreakdown.Grade
        public let reasonSummary: String?
    }

    static let optionLimit = 3

    public let cycle: Cycle
    public let rooms: [Room]
    public let scannedAt: Date
    public let mode: Mode
    public let options: [Option]

    public var grade: TeamScoreBreakdown.Grade? { options.first?.grade }
    public var reasonSummary: String? { options.first?.reasonSummary }

    fileprivate struct Key: Equatable {
        let cycle: Cycle
        let bosses: [String]
    }

    fileprivate var key: Key { Key(cycle: cycle, bosses: rooms.map(\.bossID)) }

    fileprivate var isValid: Bool {
        let roomIDs = rooms.map(\.id)
        let pins = rooms.flatMap(\.pins)
        guard !cycle.id.isEmpty, scannedAt.timeIntervalSinceReferenceDate.isFinite,
              (1...3).contains(rooms.count), Set(roomIDs).count == rooms.count,
              rooms.allSatisfy({ !$0.id.isEmpty && $0.pins.count <= 3 }),
              Set(pins).count == pins.count, (1...Self.optionLimit).contains(options.count) else { return false }

        for (index, option) in options.enumerated() {
            let agents = option.teams.flatMap(\.agents)
            guard option.rank == index + 1, option.teams.map(\.encounterID) == roomIDs,
                  Set(agents).count == agents.count,
                  zip(option.teams, rooms).allSatisfy({ team, room in
                      team.agents.count <= 3 && room.pins.isSubset(of: Set(team.agents))
                  }) else { return false }
        }
        return true
    }
}

public struct EndgameScanHistory: Hashable, Codable, Sendable {
    private static let scansPerUID = 24

    private final class Storage: @unchecked Sendable {
        var byUID: [GameUID: [EndgameScanRecord]]

        init(byUID: [GameUID: [EndgameScanRecord]] = [:]) {
            self.byUID = byUID
        }

        func copy() -> Storage { Storage(byUID: byUID) }
    }

    private var storage = Storage()

    public init() {}

    public static func == (lhs: Self, rhs: Self) -> Bool {
        if lhs.storage === rhs.storage { return true }
        return lhs.storage.byUID == rhs.storage.byUID
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(storage.byUID)
    }

    /// Newest scans first. Each cycle and ordered boss lineup appears once.
    public func records(for uid: GameUID) -> [EndgameScanRecord] { storage.byUID[uid] ?? [] }

    /// Keep the newest complete scan for a lineup. Equal timestamps keep the local scan.
    public mutating func record(_ scan: EndgameScanRecord, for uid: GameUID) {
        guard scan.isValid else { return }
        var scans = records(for: uid)
        if let index = scans.firstIndex(where: { $0.key == scan.key }) {
            guard scan.scannedAt > scans[index].scannedAt else { return }
            scans[index] = scan
        } else {
            scans.append(scan)
        }
        scans.sort { $0.scannedAt > $1.scannedAt }
        if !isKnownUniquelyReferenced(&storage) { storage = storage.copy() }
        storage.byUID[uid] = Array(scans.prefix(Self.scansPerUID))
    }

    func merging(_ other: Self) -> Self {
        var merged = self
        for (uid, scans) in other.storage.byUID {
            for scan in scans { merged.record(scan, for: uid) }
        }
        return merged
    }

    public init(from decoder: Decoder) throws {
        let accounts = try decoder.container(keyedBy: StringCodingKey.self)
        for key in accounts.allKeys {
            guard let uid = GameUID(codingKey: key),
                  var scans = try? accounts.nestedUnkeyedContainer(forKey: key) else { continue }
            while !scans.isAtEnd {
                let entry = try scans.superDecoder()
                if let scan = try? EndgameScanRecord(from: entry) {
                    record(scan, for: uid)
                }
            }
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(storage.byUID)
    }
}
