#if DEBUG
import Foundation
import StationCore

extension PublicFixtureScene {
    var agentsLink: PublicLink {
        if let board = AgentDrawerFixture.board, let link = Self.drawerLink(board) { return link }
        return switch self {
        case .agentsBangboos: PublicLink(root: .agents, extras: AgentsLinkOptions(list: .bangboos).extras)
        case .agentsHoYoLABUngraded, .agentsPartial: PublicLink(root: .agents, sheet: .build(AgentID(1371), .discs))
        case .agentsUnbuilt: PublicLink(root: .agents, sheet: .build(AgentID(1061), .overview))
        case .agentsDiffFirst, .agentsDiffRegression: PublicLink(root: .agents, sheet: .buildHistory(AgentID(1371)))
        case .agentsKitCap: PublicLink(root: .agents, sheet: .build(AgentID(1311), .overview))
        case .agentsKitFloor: PublicLink(root: .agents, sheet: .build(AgentID(1031), .overview))
        case .agentsEmptyStarred: PublicLink(root: .agents, sheet: .discDomains)
        default: PublicLink(root: .agents)
        }
    }

    private static func drawerLink(_ board: String) -> PublicLink? {
        let yixuan = AgentID(1371)
        let miyabi = AgentID(1091)
        let route: PublicSheetRoute
        switch board {
        case "04.1", "04.1b", "04.1c", "04.2", "04.6", "04.14": route = .build(yixuan, .overview)
        case "04.3": route = .build(yixuan, .discs)
        case "04.4": route = .build(yixuan, .stats)
        case "04.5": route = .build(yixuan, .kit)
        case "04.7", "04.7b": route = .buildHistory(yixuan)
        case "04.8": route = .compare([yixuan, miyabi])
        case "04.9": route = .compare([yixuan, miyabi, AgentID(1261), AgentID(1431)])
        case "04.9b": route = .compare([yixuan, miyabi])
        case "04.10": route = .shareBuild(yixuan)
        case "04.11", "04.12":
            return PublicLink(root: .agents, sheet: .bangboo(54004), extras: AgentsLinkOptions(list: .bangboos).extras)
        case "04.13": route = .discDomains
        default: return nil
        }
        return PublicLink(root: .agents, sheet: route)
    }

    func agentsSetup(_ setup: inout PublicFixture.Setup) {
        var agents = PublicFixture.AgentsSetup()
        switch self {
        case .agentsColdStart:
            setup.account = false
            setup.history = false
        case .agentsEnkaOnly:
            setup.linked = false
            agents.history = []
        case .agentsHoYoLABUngraded:
            agents.showcase = false
            agents.overlay = "agents-avatar-info-off-step.json"
        case .agentsPartial:
            agents.overlay = "agents-avatar-info-partial.json"
        case .agentsEmptyStarred:
            agents.starred = []
        case .agentsDiffFirst:
            agents.history = ["2026-12-03"]
            agents.pinned = nil
            agents.seedHistoryRoster = true
        case .agentsDiffRegression:
            agents.overlay = "agents-avatar-info-regression.json"
            agents.pinned = "2026-12-03"
        case .agentsKitCap:
            agents.showsKitCap = true
        case .agentsKitFloor:
            agents.showsKitFloor = true
        default:
            break
        }
        switch AgentDrawerFixture.board {
        case "04.1b": agents.skipBuild = 1371
        case "04.9b": agents.skipBuild = 1091
        default: break
        }
        let state = StationStateFixture.current
        if state?.singleBuildFailure != nil { agents.skipBuild = 1371 }
        if state == .emptyRoster { agents.showcase = false }
        setup.agents = agents
    }
}

extension PublicFixture {
    nonisolated struct AgentsSetup: Sendable {
        var showcase = true
        var overlay: String?
        var skipBuild: Int?
        var history = ["2026-10-20", "2026-11-02", "2026-11-18", "2026-12-03"]
        var pinned: String? = "2026-11-18"
        var starred = [1371, 1091, 1261]
        var seedHistoryRoster = false
        var showsKitCap = false
        var showsKitFloor = false

        func reply(to url: URL) -> FixtureReply? {
            let path = url.path()
            let state = StationStateFixture.current
            if path.hasSuffix("/avatar/basic") {
                if state == .gallery || state == .ledger { return .hold }
                if state == .emptyRoster { return .data(Data(#"{"retcode":0,"data":{"avatar_list":[]}}"#.utf8)) }
            }
            if path.hasSuffix("/avatar/basic") { return .file("agents-avatar-basic.json") }
            if path.hasSuffix("/buddy/info") { return .file("agents-buddy-info.json") }
            guard path.hasSuffix("/avatar/info") else { return nil }
            if let reply = state?.singleBuildFailure {
                let ids = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.filter { $0.name == "id_list[]" }
                if ids?.count == 1, ids?.first?.value == "1371" { return reply }
            }
            if state == .noEngine, let data = PublicFixture.skippingBuild(1371, engineOnly: true) { return .data(data) }
            if let skipBuild, let data = PublicFixture.skippingBuild(skipBuild) { return .data(data) }
            if showsKitCap { return PublicFixture.kitCapBuilds().map(FixtureReply.data) }
            if showsKitFloor { return PublicFixture.kitFloorBuilds().map(FixtureReply.data) }
            guard let overlay else { return .file("agents-avatar-info.json") }
            return PublicFixture.merging("agents-avatar-info.json", overlay).map(FixtureReply.data)
        }

        var showcaseReply: FixtureReply {
            let state = StationStateFixture.current
            if state == .gallery || state == .ledger { return .hold }
            if state == .emptyShowcase, let data = PublicFixture.skippingShowcase(nil) { return .data(data) }
            if state == .noEngine, let data = PublicFixture.skippingShowcase(1371, engineOnly: true) { return .data(data) }
            guard showcase else { return .status(404) }
            if let skipBuild, let data = PublicFixture.skippingShowcase(skipBuild) { return .data(data) }
            return .file("agents-enka.json")
        }
    }

    private struct History: Decodable {
        struct Entry: Decodable {
            let day: String
            let build: AgentBuild
        }

        let agent: Int
        let snapshots: [Entry]
    }

    static func seed(_ agents: AgentsSetup, on archive: inout PublicArchive) throws {
        for agent in agents.starred {
            archive.roster.setStarred(true, agent: AgentID(agent), for: role.uid)
        }
        guard let data = FixtureFiles.data("agents-history.json") else { return }
        let history = try JSONDecoder().decode(History.self, from: data)
        let profile = AgentBuildProfiles.standard[AgentID(history.agent)]
        for entry in history.snapshots where agents.history.contains(entry.day) {
            guard let day = GameDay(entry.day) else { continue }
            let snapshot = BuildSnapshot(build: entry.build, grade: DiscGradingEngine.grade(entry.build, profile: profile),
                                         takenAt: region.clock.start(of: day).addingTimeInterval(14 * 3600))
            archive.builds.record(snapshot, for: role.uid)
            if entry.day == agents.pinned { try archive.builds.pinBaseline(snapshot, for: role.uid) }
            if agents.seedHistoryRoster, let agent = PublicCatalog.bundled.agent(entry.build.agentID) {
                let summary = HoYoLABAgentSummary(id: agent.id, name: agent.name, level: entry.build.level,
                                                  mindscape: entry.build.mindscape, rarity: agent.rarity,
                                                  attribute: agent.attribute, specialty: agent.specialty)
                archive.roster.recordAgents([summary], for: role.uid, readAt: snapshot.takenAt)
            }
        }
    }

    nonisolated private static func skippingBuild(_ id: Int, engineOnly: Bool = false) -> Data? {
        editingBuilds { rows in
            rows.compactMap { row in
                guard row["id"] as? Int == id else { return row }
                return engineOnly ? row.filter { $0.key != "weapon" } : nil
            }
        }
    }

    nonisolated private static func kitCapBuilds() -> Data? {
        editingBuilds { rows in
            rows.map { row in
                guard row["id"] as? Int == 1311, var stats = row["properties"] as? [[String: Any]],
                      let atk = stats.firstIndex(where: { $0["property_name"] as? String == "atk" }) else { return row }
                var row = row
                stats[atk]["base"] = "3500"
                stats[atk]["final"] = "3500"
                row["properties"] = stats
                return row
            }
        }
    }

    nonisolated private static func kitFloorBuilds() -> Data? {
        editingBuilds { rows in
            rows.map { row in
                guard row["id"] as? Int == 1031, var discs = row["equip"] as? [[String: Any]],
                      let slot = discs.firstIndex(where: { $0["equipment_type"] as? Int == 5 }),
                      var lines = discs[slot]["properties"] as? [[String: Any]],
                      let hp = lines.firstIndex(where: { $0["property_id"] as? Int == 11103 }),
                      let ap = lines.firstIndex(where: { $0["property_id"] as? Int == 31203 }),
                      var stats = row["properties"] as? [[String: Any]] else { return row }
                // Trade three proficiency rolls for flat HP. Both kit thresholds use other stats.
                lines[hp]["base"] = "448"
                lines[ap]["base"] = "9"
                discs[slot]["properties"] = lines
                let totals = [1: "12799", 8: "248"]
                for index in stats.indices {
                    guard let id = stats[index]["property_id"] as? Int, let value = totals[id] else { continue }
                    stats[index]["base"] = value
                    stats[index]["final"] = value
                }
                var row = row
                row["equip"] = discs
                row["properties"] = stats
                return row
            }
        }
    }

    nonisolated private static func editingBuilds(_ edit: ([[String: Any]]) -> [[String: Any]]) -> Data? {
        guard let data = FixtureFiles.data("agents-avatar-info.json"),
              var root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              var payload = root["data"] as? [String: Any],
              let rows = payload["avatar_list"] as? [[String: Any]] else { return nil }
        payload["avatar_list"] = edit(rows)
        root["data"] = payload
        return try? JSONSerialization.data(withJSONObject: root)
    }

    nonisolated private static func skippingShowcase(_ id: Int?, engineOnly: Bool = false) -> Data? {
        guard let data = FixtureFiles.data("agents-enka.json"),
              var root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              var player = root["PlayerInfo"] as? [String: Any],
              var showcase = player["ShowcaseDetail"] as? [String: Any],
              let rows = showcase["AvatarList"] as? [[String: Any]] else { return nil }
        showcase["AvatarList"] = rows.compactMap { row -> [String: Any]? in
            guard id == nil || row["Id"] as? Int == id else { return row }
            return engineOnly ? row.filter { $0.key != "Weapon" } : nil
        }
        player["ShowcaseDetail"] = showcase
        root["PlayerInfo"] = player
        return try? JSONSerialization.data(withJSONObject: root)
    }

    nonisolated static func agentDrawerWikiReply(for url: URL) -> FixtureReply? {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let title = items.first { $0.name == "titles" }?.value
        let template = items.first { $0.name == "text" }?.value
        let articles = ["Yixuan", "Butler"]
        let templates = ["{{Skill Table|Yixuan}}", "{{Skill Table|Butler}}", "{{Skill Table/Bangboo|Butler}}",
                         "{{Bangboo System Optimization and Stats|Butler}}"]
        if title.map(articles.contains) == true || template.map(templates.contains) == true { return .network }
        return nil
    }

    nonisolated static func merging(_ base: String, _ overlay: String) -> Data? {
        func list(_ name: String) -> (root: [String: Any], agents: [[String: Any]])? {
            guard let data = FixtureFiles.data(name),
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let agents = (root["data"] as? [String: Any])?["avatar_list"] as? [[String: Any]] else { return nil }
            return (root, agents)
        }
        guard var (root, agents) = list(base), let changes = list(overlay)?.agents else { return nil }
        for change in changes {
            guard let index = agents.firstIndex(where: { $0["id"] as? Int == change["id"] as? Int }) else { continue }
            agents[index] = change
        }
        root["data"] = ["avatar_list": agents]
        return try? JSONSerialization.data(withJSONObject: root)
    }
}
#endif
