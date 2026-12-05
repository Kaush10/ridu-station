#if DEBUG
import Foundation
import StationCore

extension PublicFixtureScene {
    var agentsLink: PublicLink {
        switch self {
        case .agentsBangboos: PublicLink(root: .agents, extras: AgentsLinkOptions(list: .bangboos).extras)
        case .agentsHoYoLABUngraded, .agentsPartial: PublicLink(root: .agents, sheet: .build(AgentID(1371), .discs))
        case .agentsUnbuilt: PublicLink(root: .agents, sheet: .build(AgentID(1061), .overview))
        case .agentsDiffFirst, .agentsDiffRegression: PublicLink(root: .agents, sheet: .buildHistory(AgentID(1371)))
        case .agentsEmptyStarred: PublicLink(root: .agents, sheet: .discDomains)
        default: PublicLink(root: .agents)
        }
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
        case .agentsDiffRegression:
            agents.overlay = "agents-avatar-info-regression.json"
            agents.pinned = "2026-12-03"
        default:
            break
        }
        setup.agents = agents
    }
}

extension PublicFixture {
    nonisolated struct AgentsSetup: Sendable {
        var showcase = true
        var overlay: String?
        var history = ["2026-10-20", "2026-11-02", "2026-11-18", "2026-12-03"]
        var pinned: String? = "2026-11-18"
        var starred = [1371, 1091, 1261]

        func reply(to path: String) -> FixtureReply? {
            if path.hasSuffix("/avatar/basic") { return .file("agents-avatar-basic.json") }
            if path.hasSuffix("/buddy/info") { return .file("agents-buddy-info.json") }
            guard path.hasSuffix("/avatar/info") else { return nil }
            guard let overlay else { return .file("agents-avatar-info.json") }
            return PublicFixture.merging("agents-avatar-info.json", overlay).map(FixtureReply.data)
        }

        var showcaseReply: FixtureReply { showcase ? .file("agents-enka.json") : .status(404) }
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
        }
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
