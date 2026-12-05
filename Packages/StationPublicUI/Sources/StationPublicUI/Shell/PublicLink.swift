import Foundation
import StationCore
import StationDesignKit

public enum PublicSheetRoute: Hashable, Identifiable, Sendable {
    /// Today's day activity sheet; nil opens today.
    case day(GameDay?)
    /// An event, by ID or name: Today's event sheet or the Events detail, depending on the root.
    case event(String?)
    case codes
    case account
    /// The Account sheet with one of its own sheets open on top.
    case accountPage(PublicAccountPage)
    /// An endgame cycle's detail; nil opens the cycle the head shares.
    case cycle(EndgameCycleRef?)
    case season(EndgameMode?)
    case teams(EndgameMode?)
    /// The share card for a cycle; nil shares the cycle the head shares.
    case share(EndgameCycleRef?)
    case build(AgentID, BuildTab)
    case buildHistory(AgentID)
    /// Up to four agents side by side.
    case compare([AgentID])
    case bangboo(Int)
    case discDomains
    case shareBuild(AgentID)
    case pulls(PullsSheet)

    public var id: String {
        switch self {
        case .day(let day): "day:\(day?.description ?? "")"
        case .event(let event): "event:\(event ?? "")"
        case .codes: "codes"
        case .account: "account"
        case .accountPage(let page): "account:\(page.rawValue)"
        case .cycle(let ref): "cycle:\(ref?.path ?? "")"
        case .season(let mode): "season:\(mode?.rawValue ?? "")"
        case .teams(let mode): "teams:\(mode?.rawValue ?? "")"
        case .share(let ref): "share:\(ref?.path ?? "")"
        case .build(let agent, let tab): "build:\(agent.rawValue):\(tab.rawValue)"
        case .buildHistory(let agent): "history:\(agent.rawValue)"
        case .compare(let agents): "compare:" + agents.map { String($0.rawValue) }.joined(separator: ",")
        case .bangboo(let id): "bangboo:\(id)"
        case .discDomains: "domains"
        case .shareBuild(let agent): "shareBuild:\(agent.rawValue)"
        case .pulls(let sheet): "pulls:\(sheet.path)"
        }
    }

    func belongs(to root: PublicRoot) -> Bool {
        switch self {
        case .account, .accountPage: true
        case .day: root == .today
        case .event: root == .today || root == .events
        case .codes: root == .events
        case .cycle, .season, .teams, .share: root == .endgame
        case .build, .buildHistory, .compare, .bangboo, .discDomains, .shareBuild: root == .agents
        case .pulls: root == .pulls
        }
    }
}

extension EndgameCycleRef {
    var path: String { "\(mode.rawValue)-\(id)" }

    init?(path: String) {
        let parts = path.split(separator: "-", maxSplits: 1)
        guard parts.count == 2, let mode = EndgameMode(rawValue: String(parts[0])), let id = Int(parts[1]) else {
            return nil
        }
        self.init(mode, id)
    }
}

public enum BuildTab: String, CaseIterable, Hashable, Sendable {
    case overview, discs, stats
}

nonisolated public enum CodexCategory: String, CaseIterable, Identifiable, Hashable, Sendable {
    case bosses, wEngines, driveDiscs, bangboos

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .bosses: "Bosses"
        case .wEngines: "W-Engines"
        case .driveDiscs: "Drive Discs"
        case .bangboos: "Bangboos"
        }
    }
}

nonisolated public enum BossDossierTab: String, CaseIterable, Identifiable, Hashable, Sendable {
    case thisCycle, bossIntel, yourRuns

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .thisCycle: "This Cycle"
        case .bossIntel: "Boss Intel"
        case .yourRuns: "Your Runs"
        }
    }
}

nonisolated public enum CodexSheetRoute: Hashable, Identifiable, Sendable {
    case bossDossier(bossName: String, cycleId: String? = nil, tab: BossDossierTab = .thisCycle)
    case wEngine(id: Int? = nil, name: String)
    case driveDisc(id: Int? = nil, name: String)
    case bangboo(name: String)
    case stageBuffs(cycleId: String? = nil)

    public var id: String {
        switch self {
        case .bossDossier(let boss, let cycleId, let tab):
            "boss:\(boss):\(cycleId ?? ""):\(tab.rawValue)"
        case .wEngine(let id, let name):
            "wEngine:\(id.map(String.init) ?? ""):\(name)"
        case .driveDisc(let id, let name):
            "driveDisc:\(id.map(String.init) ?? ""):\(name)"
        case .bangboo(let name):
            "codexBangboo:\(name)"
        case .stageBuffs(let cycleId):
            "stageBuffs:\(cycleId ?? "")"
        }
    }

    func belongs(to root: PublicRoot) -> Bool {
        switch self {
        case .bossDossier: root == .codex || root == .endgame
        case .wEngine, .driveDisc, .bangboo: root == .codex
        case .stageBuffs: root == .codex || root == .endgame
        }
    }
}

/// A Public place: `<root>?detent=<compact|medium|expanded>&sheet=<…>`, with `day=yyyy-MM-dd`, `event=<id or name>`,
/// `cycle=<shiyu|assault>-<id>`, `mode=<shiyu|assault>`, `agent=<id>` (and `tab=<overview|discs|stats>`),
/// `agents=<id,id>`, `bangboo=<id>` or `page=<backup|signIn|uid|verify>` naming what the sheet shows; Pulls sheets read
/// `channel` and `target`; Codex and Endgame companion sheets accept `boss`, `wEngine`, `driveDisc`, `buffs`, `id`,
/// `name`, and `tab`. `share` is the cycle's card on Endgame and the
/// agent's build card on Agents. Other keys are kept in `extras` for the root to read.
public struct PublicLink: Hashable, Sendable {
    private static let scheme = "ridustation"

    static func url(to root: PublicRoot) -> URL {
        URL(string: "\(scheme)://public/\(root.rawValue)")!
    }

    public var root: PublicRoot
    public var detent: HeadDetent?
    public var sheet: PublicSheetRoute?
    public var codexSheet: CodexSheetRoute?
    public var extras: [String: String]

    public init(root: PublicRoot, detent: HeadDetent? = nil, sheet: PublicSheetRoute? = nil,
                codexSheet: CodexSheetRoute? = nil, extras: [String: String] = [:]) {
        self.root = root
        self.detent = detent
        self.sheet = sheet
        self.codexSheet = codexSheet
        self.extras = extras
    }

    public init?(path: String) {
        let parts = path.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let rootName = parts[0].trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let root = PublicRoot(rawValue: rootName) else { return nil }
        var query: [String: String] = [:]
        for pair in parts.count > 1 ? parts[1].split(separator: "&") : [] {
            let field = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let value = field.count > 1 ? String(field[1]) : ""
            query[String(field[0])] = (value.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? value)
        }
        var detent: HeadDetent?
        if let name = query["detent"] {
            guard let parsed = HeadDetent(rawValue: name) else { return nil }
            detent = parsed
        }
        var sheet: PublicSheetRoute?
        var codexSheet: CodexSheetRoute?
        if let name = query["sheet"] {
            switch name {
            case "day":
                let day = query["day"].map(GameDay.init)
                if day == .some(nil) { return nil }
                sheet = .day(day ?? nil)
            case "event": sheet = .event(query["event"].flatMap { $0.isEmpty ? nil : $0 })
            case "codes": sheet = .codes
            case "account":
                let page = query["page"].map(PublicAccountPage.init(rawValue:))
                if page == .some(nil) { return nil }
                sheet = (page ?? nil).map(PublicSheetRoute.accountPage) ?? .account
            case "boss":
                guard let boss = query["boss"], !boss.isEmpty else { return nil }
                let tab: BossDossierTab
                if let rawTab = query["tab"] {
                    guard let parsed = BossDossierTab(rawValue: rawTab) else { return nil }
                    tab = parsed
                } else {
                    tab = .thisCycle
                }
                codexSheet = .bossDossier(bossName: boss, cycleId: query["cycleId"].flatMap { $0.isEmpty ? nil : $0 },
                                          tab: tab)
            case "wEngine":
                let id = query["id"].flatMap(Int.init)
                let engineName = query["name"] ?? ""
                guard id != nil || !engineName.isEmpty else { return nil }
                codexSheet = .wEngine(id: id, name: engineName)
            case "driveDisc":
                let id = query["id"].flatMap(Int.init)
                let discName = query["name"] ?? ""
                guard id != nil || !discName.isEmpty else { return nil }
                codexSheet = .driveDisc(id: id, name: discName)
            case "buffs":
                codexSheet = .stageBuffs(cycleId: query["cycleId"].flatMap { $0.isEmpty ? nil : $0 })
            case _ where root == .pulls:
                guard let pulls = PullsSheet(name: name, query: query) else { return nil }
                sheet = .pulls(pulls)
            case "share" where root == .agents:
                guard let agent = Self.agent(query["agent"]) else { return nil }
                sheet = .shareBuild(agent)
            case "cycle", "share":
                let ref = query["cycle"].map(EndgameCycleRef.init(path:))
                if ref == .some(nil) { return nil }
                sheet = name == "cycle" ? .cycle(ref ?? nil) : .share(ref ?? nil)
            case "season", "teams":
                let mode = query["mode"].map(EndgameMode.init(rawValue:))
                if mode == .some(nil) { return nil }
                sheet = name == "season" ? .season(mode ?? nil) : .teams(mode ?? nil)
            case "build":
                guard let agent = Self.agent(query["agent"]) else { return nil }
                guard let tab = query["tab"].map(BuildTab.init) ?? .overview else { return nil }
                sheet = .build(agent, tab)
            case "history":
                guard let agent = Self.agent(query["agent"]) else { return nil }
                sheet = .buildHistory(agent)
            case "compare":
                let agents = (query["agents"] ?? "").split(separator: ",").map { Self.agent(String($0)) }
                guard (1...4).contains(agents.count), !agents.contains(nil) else { return nil }
                sheet = .compare(agents.compactMap(\.self))
            case "bangboo" where root == .codex:
                guard let bangbooName = query["name"], !bangbooName.isEmpty else { return nil }
                codexSheet = .bangboo(name: bangbooName)
            case "bangboo":
                guard let id = query["bangboo"].flatMap(Int.init) else { return nil }
                sheet = .bangboo(id)
            case "domains": sheet = .discDomains
            default: return nil
            }
            if let sheet {
                guard sheet.belongs(to: root) else { return nil }
            }
            if let codexSheet {
                guard codexSheet.belongs(to: root) else { return nil }
            }
        }
        let named = ["detent", "sheet", "day", "event", "cycle", "mode", "agent", "agents", "tab", "bangboo", "page",
                     "channel", "target", "boss", "cycleId", "id", "name"]
        self.init(root: root, detent: detent, sheet: sheet, codexSheet: codexSheet,
                  extras: query.filter { !named.contains($0.key) })
    }

    private static func agent(_ text: String?) -> AgentID? {
        text.flatMap(Int.init).map { AgentID($0) }
    }

    public init?(url: URL) {
        guard url.scheme == Self.scheme, url.host() == "public" else { return nil }
        var path = url.path()
        if let query = url.query(percentEncoded: true) { path += "?" + query }
        self.init(path: path)
    }
}

struct AgentsLinkOptions: Hashable {
    var list: AgentsList?
    var face: AgentsHeadFace?
    var sort: AgentsQuery.Sort?
    var attribute: Attribute?
    var search: String?
    var select: [AgentID]?

    var extras: [String: String] {
        let keys: [String: String?] = [
            "list": list?.rawValue, "head": face?.rawValue, "sort": sort?.rawValue, "attribute": attribute?.rawValue,
            "search": search, "select": select?.map { String($0.rawValue) }.joined(separator: ","),
        ]
        return keys.compactMapValues(\.self)
    }

    func applied(to query: AgentsQuery) -> AgentsQuery {
        var query = query
        if let sort { query.sort = sort }
        if let attribute { query = AgentsToken.query(query, keeping: [.attribute(attribute)]) }
        if let search { query.text = search }
        return query
    }
}

extension AgentsLinkOptions {
    init(extras: [String: String]) {
        self.init(list: extras["list"].flatMap(AgentsList.init(rawValue:)),
                  face: extras["head"].flatMap(AgentsHeadFace.init(rawValue:)),
                  sort: extras["sort"].flatMap(AgentsQuery.Sort.init(rawValue:)),
                  attribute: extras["attribute"].map(Attribute.init(rawValue:)),
                  search: extras["search"],
                  select: extras["select"].map { $0.split(separator: ",").compactMap { Int($0).map { AgentID($0) } } })
    }
}
