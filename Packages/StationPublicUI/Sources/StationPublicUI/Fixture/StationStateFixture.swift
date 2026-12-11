#if DEBUG
import Foundation
import StationCore

nonisolated public enum StationStateFixture: String, CaseIterable, Sendable {
    case cold = "agents.coldStart"
    case enka = "agents.enkaOnly"
    case gallery = "agents.readingGallery"
    case ledger = "agents.readingLedger"
    case emptyShowcase = "agents.emptyShowcase"
    case emptyRoster = "agents.emptyRoster"
    case expired = "build.sessionExpired"
    case captcha = "build.captchaRequired"
    case privateRecord = "build.chroniclePrivate"
    case limited = "build.rateLimited"
    case disconnected = "build.offline"
    case maintenance = "build.maintenance"
    case http = "build.httpError"
    case partial = "build.partial"
    case ungraded = "build.ungraded"
    case noEngine = "build.noEngine"
    case offline = "codex.offline"
    case saved = "codex.offlineDrawer"
    case retry = "codex.retry"
    case loading = "codex.loading"
    case disc = "codex.loadingDisc"
    case buffs = "codex.loadingBuffs"
    case empty = "codex.emptyFilters"

    public static let current = Self(arguments: ProcessInfo.processInfo.arguments)

    init?(arguments: [String]) {
        guard let index = arguments.firstIndex(of: "-stationState"), arguments.indices.contains(index + 1) else { return nil }
        self.init(rawValue: arguments[index + 1])
    }

    @MainActor public var scene: PublicFixtureScene {
        switch self {
        case .cold: .agentsColdStart
        case .enka, .emptyShowcase: .agentsEnkaOnly
        case .partial: .agentsPartial
        case .ungraded: .agentsHoYoLABUngraded
        case .offline, .saved, .retry: .codexOffline
        case .empty, .loading, .disc, .buffs: .codex
        default: .agents
        }
    }

    var drawerBoard: String? {
        switch self {
        case .saved: "08.8b"
        case .retry: "08.8c"
        case .loading: "08.8d"
        case .disc: "08.8d-disc"
        case .buffs: "08.8d-buffs"
        default: nil
        }
    }

    @MainActor public var link: PublicLink {
        switch self {
        case .offline, .empty: PublicLink(root: .codex)
        case .saved, .retry:
            PublicLink(root: .codex, codexSheet: .wEngine(id: 14137, name: "Qingming Birdcage"),
                       extras: ["category": "wEngines", "specialty": "Rupture"])
        case .disc: PublicLink(root: .codex, codexSheet: .driveDisc(name: "Woodpecker Electro"))
        case .buffs, .loading: PublicLink(root: .codex, codexSheet: .stageBuffs())
        case .cold, .enka, .gallery, .ledger, .emptyShowcase, .emptyRoster: PublicLink(root: .agents)
        default: PublicLink(root: .agents, sheet: .build(AgentID(1371), .overview))
        }
    }

    @MainActor public func prepare(_ navigation: PublicNavigation) {
        if self == .empty {
            navigation.codexSearch = CodexSearchQuery(category: .wEngines, text: "qing",
                                                      tokens: [.specialty(.rupture), .rank(.b)])
        }
        let layout = self == .ledger ? CodexListLayout.ledger : .gallery
        var values: [String: Any] = [CodexListScope.agents.layoutKey: layout.rawValue]
        if self == .saved || self == .retry {
            values[CodexListScope.codex(.wEngines).layoutKey] = CodexListLayout.ledger.rawValue
        }
        let arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        UserDefaults.standard.setVolatileDomain(values.merging(arguments) { _, arg in arg }, forName: UserDefaults.argumentDomain)
    }

    var singleBuildFailure: FixtureReply? {
        switch self {
        case .expired: .data(Data(#"{"retcode":-100,"message":"expired"}"#.utf8))
        case .captcha: .data(Data(#"{"retcode":1034,"message":"verify"}"#.utf8))
        case .privateRecord: .data(Data(#"{"retcode":10102,"message":"private"}"#.utf8))
        case .limited: .status(429)
        case .disconnected: .failure(.notConnectedToInternet)
        case .maintenance: .status(503)
        case .http: .status(500)
        default: nil
        }
    }
}
#endif
