import Foundation

public struct EndgameAgent: Hashable, Codable, Sendable {
    public let id: AgentID
    public let level: Int
    public let rarity: Rarity?
    public let attribute: Attribute?
    public let mindscape: Int
    public let icon: URL?

    public init(id: AgentID, level: Int, rarity: Rarity?, attribute: Attribute?, mindscape: Int, icon: URL?) {
        self.id = id
        self.level = level
        self.rarity = rarity
        self.attribute = attribute
        self.mindscape = mindscape
        self.icon = icon
    }
}

public struct EndgameBangboo: Hashable, Codable, Sendable {
    public let id: Int
    public let level: Int?
    public let rarity: Rarity?
    public let icon: URL?

    public init(id: Int, level: Int?, rarity: Rarity?, icon: URL?) {
        self.id = id
        self.level = level
        self.rarity = rarity
        self.icon = icon
    }
}

public struct EndgameTeam: Hashable, Codable, Sendable {
    public let agents: [EndgameAgent]
    public let bangboo: EndgameBangboo?

    public init(agents: [EndgameAgent], bangboo: EndgameBangboo?) {
        self.agents = agents
        self.bangboo = bangboo
    }

    public var agentIDs: Set<AgentID> { Set(agents.map(\.id)) }
}

public enum ElementalAffinity: Int, Codable, Sendable {
    case resistance = -1
    case neutral = 0
    case weakness = 1
}

public struct ShiyuCycle: Hashable, Codable, Sendable {
    public enum Rating: String, Codable, CaseIterable, Sendable {
        case b = "B"
        case a = "A"
        case s = "S"
        case sPlus = "S+"
    }

    public enum Outcome: Hashable, Codable, Sendable {
        case notAttempted
        /// Frontiers cleared without a rating on the critical node yet.
        case reached(frontier: Int)
        case cleared(rating: Rating, frontier: Int, score: Int?)
    }

    public struct Buff: Hashable, Codable, Sendable {
        public let name: String
        public let text: String
        public let icon: URL?

        public var title: String { name }
        public var description: String { text }

        public init(name: String, text: String, icon: URL? = nil) {
            self.name = name
            self.text = text
            self.icon = icon
        }
    }

    public struct Monster: Hashable, Codable, Sendable {
        public let id: Int
        public let name: String
        public let level: Int?
        public let affinities: [Attribute: ElementalAffinity]

        public init(id: Int, name: String, level: Int?, affinities: [Attribute: ElementalAffinity]) {
            self.id = id
            self.name = name
            self.level = level
            self.affinities = affinities
        }
    }

    public struct Node: Hashable, Codable, Sendable {
        public let score: Int?
        public let clearSeconds: Int?
        public let team: EndgameTeam
        public let maxScore: Int?
        public let buffs: [Buff]
        public let monsters: [Monster]

        public init(score: Int?, clearSeconds: Int?, team: EndgameTeam, maxScore: Int? = nil,
                    buffs: [Buff] = [], monsters: [Monster] = []) {
            self.score = score
            self.clearSeconds = clearSeconds
            self.team = team
            self.maxScore = maxScore
            self.buffs = buffs
            self.monsters = monsters
        }

        private enum CodingKeys: String, CodingKey {
            case score, clearSeconds, team, maxScore, buffs, monsters
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.init(score: try container.decodeIfPresent(Int.self, forKey: .score),
                      clearSeconds: try container.decodeIfPresent(Int.self, forKey: .clearSeconds),
                      team: try container.decode(EndgameTeam.self, forKey: .team),
                      maxScore: try container.decodeIfPresent(Int.self, forKey: .maxScore),
                      buffs: try container.decodeIfPresent([Buff].self, forKey: .buffs) ?? [],
                      monsters: try container.decodeIfPresent([Monster].self, forKey: .monsters) ?? [])
        }
    }

    public struct PreClearNode: Hashable, Codable, Sendable {
        public let layerID: Int?
        public let maxScore: Int?
        public let buffs: [Buff]
        public let monsters: [Monster]
    }

    public struct Frontier: Hashable, Codable, Sendable {
        public let number: Int
        public let isCritical: Bool
        public let rating: Rating?
        public let clearedAt: Date?
        public let nodes: [Node]
        public let buffs: [Buff]
        public let preClearNodes: [PreClearNode]

        public init(number: Int, isCritical: Bool, rating: Rating?, clearedAt: Date?, nodes: [Node], buffs: [Buff] = [],
                    preClearNodes: [PreClearNode] = []) {
            self.number = number
            self.isCritical = isCritical
            self.rating = rating
            self.clearedAt = clearedAt
            self.nodes = nodes
            self.buffs = buffs
            self.preClearNodes = preClearNodes
        }

        private enum CodingKeys: String, CodingKey {
            case number, isCritical, rating, clearedAt, nodes, buffs, preClearNodes
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.init(number: try container.decode(Int.self, forKey: .number),
                      isCritical: try container.decode(Bool.self, forKey: .isCritical),
                      rating: try container.decodeIfPresent(Rating.self, forKey: .rating),
                      clearedAt: try container.decodeIfPresent(Date.self, forKey: .clearedAt),
                      nodes: try container.decode([Node].self, forKey: .nodes),
                      buffs: try container.decodeIfPresent([Buff].self, forKey: .buffs) ?? [],
                      preClearNodes: try container.decodeIfPresent([PreClearNode].self, forKey: .preClearNodes) ?? [])
        }
    }

    public static let frontierCount = 7

    public let id: Int
    public let opens: Date
    public let closes: Date
    public let outcome: Outcome
    public let maxScore: Int?
    public let topRankBasisPoints: Int?
    public let clearSeconds: Int?
    public let frontiers: [Frontier]

    public init(id: Int, opens: Date, closes: Date, outcome: Outcome, maxScore: Int? = nil,
                topRankBasisPoints: Int? = nil, clearSeconds: Int? = nil, frontiers: [Frontier] = []) {
        self.id = id
        self.opens = opens
        self.closes = closes
        self.outcome = outcome
        self.maxScore = maxScore
        self.topRankBasisPoints = topRankBasisPoints
        self.clearSeconds = clearSeconds
        self.frontiers = frontiers
    }

    public var critical: Frontier? { frontiers.first(where: \.isCritical) }

    private enum CodingKeys: String, CodingKey {
        case id, opens, closes, outcome, maxScore, topRankBasisPoints, clearSeconds, frontiers
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try container.decode(Int.self, forKey: .id),
                  opens: try container.decode(Date.self, forKey: .opens),
                  closes: try container.decode(Date.self, forKey: .closes),
                  outcome: try container.decode(Outcome.self, forKey: .outcome),
                  maxScore: try container.decodeIfPresent(Int.self, forKey: .maxScore),
                  topRankBasisPoints: try container.decodeIfPresent(Int.self, forKey: .topRankBasisPoints),
                  clearSeconds: try container.decodeIfPresent(Int.self, forKey: .clearSeconds),
                  frontiers: try container.decodeIfPresent([Frontier].self, forKey: .frontiers) ?? [])
    }
}

public struct AssaultCycle: Hashable, Codable, Sendable {
    public struct Buff: Hashable, Codable, Sendable {
        public let name: String
        public let text: String
        public let icon: URL?

        public var description: String { text }
        public var iconURL: URL? { icon }

        private static let colorTagRegex = try! NSRegularExpression(
            pattern: #"<color=[^<>\r\n]+>|</color>"#,
            options: [.caseInsensitive]
        )

        public init(name: String, text: String, icon: URL?) {
            self.name = name
            var cleaned = text
            if cleaned.utf8.contains(UInt8(ascii: "<")) {
                let range = NSRange(cleaned.startIndex..<cleaned.endIndex, in: cleaned)
                cleaned = Self.colorTagRegex.stringByReplacingMatches(in: cleaned, range: range, withTemplate: "")
            }
            if cleaned.utf8.contains(UInt8(ascii: "\\")) {
                cleaned = cleaned.replacingOccurrences(of: #"\n"#, with: "\n")
            }
            self.text = cleaned
            self.icon = icon
        }

        private enum CodingKeys: String, CodingKey {
            case name, text, icon
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.init(name: try container.decode(String.self, forKey: .name),
                      text: try container.decode(String.self, forKey: .text),
                      icon: try container.decodeIfPresent(URL.self, forKey: .icon))
        }
    }

    public struct Run: Hashable, Codable, Sendable {
        public let boss: String
        public let stars: Int
        public let score: Int
        public let bossIcon: URL?
        public let bossArt: URL?
        public let buffs: [Buff]
        public let team: EndgameTeam?
        public let challengedAt: Date?
        public let maxScore: Int?
        public let bossArtCandidates: [URL]

        public var portraitURL: URL? {
            bossIcon.flatMap(CompanionURL.https) ?? bossArtCandidates.first
        }

        public init(boss: String, stars: Int, score: Int, bossIcon: URL? = nil, bossArt: URL? = nil,
                    buffs: [Buff] = [], team: EndgameTeam? = nil, challengedAt: Date? = nil, maxScore: Int? = nil,
                    bossArtCandidates: [URL]? = nil) {
            self.boss = boss
            self.stars = stars
            self.score = score
            let masked = CatalogEndgame.containsTripleQuestionMark(CatalogEndgame.Boss.key(boss))
            self.bossIcon = masked ? nil : bossIcon
            self.bossArt = masked ? nil : bossArt
            self.buffs = buffs
            self.team = team
            self.challengedAt = challengedAt
            self.maxScore = maxScore
            let candidates = bossArtCandidates ?? [bossArt, bossIcon].compactMap { $0 }
            self.bossArtCandidates = masked ? [] : uniqueEndgameValues(candidates.compactMap(CompanionURL.https))
        }

        private enum CodingKeys: String, CodingKey {
            case boss, stars, score, bossIcon, bossArt, buffs, team, challengedAt, maxScore, bossArtCandidates
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.init(boss: try container.decode(String.self, forKey: .boss),
                      stars: try container.decode(Int.self, forKey: .stars),
                      score: try container.decode(Int.self, forKey: .score),
                      bossIcon: try container.decodeIfPresent(URL.self, forKey: .bossIcon),
                      bossArt: try container.decodeIfPresent(URL.self, forKey: .bossArt),
                      buffs: try container.decodeIfPresent([Buff].self, forKey: .buffs) ?? [],
                      team: try container.decodeIfPresent(EndgameTeam.self, forKey: .team),
                      challengedAt: try container.decodeIfPresent(Date.self, forKey: .challengedAt),
                      maxScore: try container.decodeIfPresent(Int.self, forKey: .maxScore),
                      bossArtCandidates: try container.decodeIfPresent([URL].self, forKey: .bossArtCandidates))
        }
    }

    public static let maxStars = 9

    public let id: Int
    public let opens: Date
    public let closes: Date
    public let stars: Int
    public let score: Int
    public let runs: [Run]
    public let topRankBasisPoints: Int?
    /// Percentage points, including zero when the provider reports it.
    public let rankPercent: Double?
    public let totalMaxScore: Int?
    public let roomMaxScore: Int?
    public let hasHard: Bool
    public let hardChallenges: [Run]
    public let hardRankPercent: Double?

    public init(id: Int, opens: Date, closes: Date, stars: Int, score: Int, runs: [Run],
                topRankBasisPoints: Int? = nil, rankPercent: Double? = nil, totalMaxScore: Int? = nil,
                roomMaxScore: Int? = nil, hasHard: Bool = false, hardChallenges: [Run] = [], hardRankPercent: Double? = nil) {
        self.id = id
        self.opens = opens
        self.closes = closes
        self.stars = stars
        self.score = score
        self.runs = runs
        self.topRankBasisPoints = topRankBasisPoints
        self.rankPercent = rankPercent ?? topRankBasisPoints.map { Double($0) / 100 }
        self.totalMaxScore = totalMaxScore
        self.roomMaxScore = roomMaxScore
        self.hasHard = hasHard
        self.hardChallenges = hardChallenges
        self.hardRankPercent = hardRankPercent
    }

    private enum CodingKeys: String, CodingKey {
        case id, opens, closes, stars, score, runs, topRankBasisPoints, rankPercent
        case totalMaxScore, roomMaxScore, hasHard, hardChallenges, hardRankPercent
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try container.decode(Int.self, forKey: .id),
                  opens: try container.decode(Date.self, forKey: .opens),
                  closes: try container.decode(Date.self, forKey: .closes),
                  stars: try container.decode(Int.self, forKey: .stars),
                  score: try container.decode(Int.self, forKey: .score),
                  runs: try container.decode([Run].self, forKey: .runs),
                  topRankBasisPoints: try container.decodeIfPresent(Int.self, forKey: .topRankBasisPoints),
                  rankPercent: try container.decodeIfPresent(Double.self, forKey: .rankPercent),
                  totalMaxScore: try container.decodeIfPresent(Int.self, forKey: .totalMaxScore),
                  roomMaxScore: try container.decodeIfPresent(Int.self, forKey: .roomMaxScore),
                  hasHard: try container.decodeIfPresent(Bool.self, forKey: .hasHard) ?? false,
                  hardChallenges: try container.decodeIfPresent([Run].self, forKey: .hardChallenges) ?? [],
                  hardRankPercent: try container.decodeIfPresent(Double.self, forKey: .hardRankPercent))
    }
}

func uniqueEndgameValues<Value: Hashable>(_ values: [Value]) -> [Value] {
    var seen: Set<Value> = []
    return values.filter { seen.insert($0).inserted }
}
