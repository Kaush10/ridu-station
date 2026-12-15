import Foundation
import StationCore
import Synchronization
import Testing
@testable import StationPublicUI

struct CompanionDepthTests {
    private let now = america(11, 27, 6, 0)

    @Test func bangbooReferenceReadsSkillsAndMaxLevelStats() async {
        let station = makeStation()
        let result = await station.loadBangbooDepth(named: "Butler")
        guard case .ready(let board, let cachedAt) = result else {
            Issue.record("Expected Butler's Wiki skills and max-level stats")
            return
        }
        #expect(cachedAt == nil)
        #expect(board.skills.map(\.label) == ["Active Skill", "Additional Ability", "Chain Attack"])
        #expect(board.skills.map(\.name) == ["Tea Break", "Personal Butler", "Afternoon Dessert"])
        #expect(board.skills.first { $0.label == "Additional Ability" }?.description.text
            == "When there are 2 Victoria Housekeeping Agents: Restores more Energy.")
        #expect(board.stats == [.init(.hp, 5_095), .init(.atk, 7_896), .init(.critRate, 50)])
        let level50 = board.entry.statsByLevel?[50].map(BangbooDepthBoard.amounts)
        #expect(level50 == [.init(.hp, 4_273), .init(.atk, 4_012), .init(.critRate, 50)])
    }

    @Test func agentKitOrdersPrimaryAndCoreSkillsAndAllSixMindscapes() async throws {
        let station = makeStation()
        let codex = CodexBoard(station.inputs)
        let found = codex.rowIDs(CodexSearchEngine(station.inputs).search(CodexSearchQuery(category: .agents, text: "Nicole Demara")).matches)
        let agents = codex.agents.filter { found.contains("\($0.id.rawValue)") }
        #expect(agents.map(\.name) == ["Nicole"])
        let agent = try #require(agents.first)
        let result = await station.loadAgentKit(named: agent.referenceName)
        guard case .ready(let board, _) = result else {
            Issue.record("Expected Nicole's Wiki kit")
            return
        }
        #expect(board.skills.map(\.label) == ["Basic Attack", "Dodge", "Assist", "Special Attack", "Chain Attack",
                                              "Core Passive", "Additional Ability"])
        #expect(board.skills.suffix(2).map(\.name) == ["Mechanical Case", "Hare of Many Burrows"])
        #expect(board.mindscapes.map(\.label) == ["M1", "M2", "M3", "M4", "M5", "M6"])
        #expect(board.mindscapes.last?.description.text == "Raise CRIT Rate.")
    }

    @Test func shiyuProjectsTwoHalvesAndScoredRoomsWithTheirOwnAffinities() async throws {
        let station = makeStation()
        let result = await station.loadShiyuFrontiers()
        guard case .ready(let board, _) = result else {
            Issue.record("Expected the active Shiyu rotation for America")
            return
        }
        #expect(board.cycleID == "2026-11-27")
        #expect(board.opens == america(11, 27, 4, 0))
        #expect(board.stages.map(\.number) == [1, 5])
        let first = try #require(board.stages.first)
        #expect(first.encounters.map(\.title) == ["First half", "Second half"])
        #expect(first.encounters.first?.recommendedAttributes == [.fire, .physical])
        #expect(first.encounters.first?.weaknesses == [.ice])
        #expect(first.encounters.last?.enemyNames == ["Patrolboo"])
        #expect(first.encounters.last?.weaknesses == [.fire, .wind])
        #expect(first.encounters.last?.resistances == [.ether])
        let room = try #require(board.stages.last?.encounters.first)
        #expect(room.title == "Room 3")
        #expect(room.target?.text == "Reach 25,000 points")
        #expect(room.weaknesses == [.wind, .electric])
        #expect(room.resistances == [.physical])
    }

    @Test func offlineReadsKeepTheirDataAndReportAColdMiss() async {
        let online = makeStation()
        _ = await online.loadBangbooDepth(named: "Butler")
        _ = await online.loadAgentKit(named: "Nicole")
        _ = await online.loadShiyuFrontiers()

        let offline = makeStation(cache: online.services.companionCacheDirectory,
                                  now: now.addingTimeInterval(3_601), offline: { true })
        await offline.loadBossIntel(named: "Dead End Butcher")
        if case .ready(let board, let cachedAt) = await offline.loadBangbooDepth(named: "Butler") {
            #expect(cachedAt == now)
            #expect(board.skills.first?.name == "Tea Break")
        } else {
            Issue.record("Expected Butler's cached skills")
        }
        if case .ready(let board, let cachedAt) = await offline.loadAgentKit(named: "Nicole Demara") {
            #expect(cachedAt == now)
            #expect(board.mindscapes.last?.label == "M6")
        } else {
            Issue.record("Expected Nicole's cached kit")
        }
        if case .ready(let board, let cachedAt) = await offline.loadShiyuFrontiers() {
            #expect(cachedAt == now)
            #expect(board.stages.last?.number == 5)
        } else {
            Issue.record("Expected the cached Shiyu rotation")
        }
        #expect(offline.inputs.companion.isOffline)
        let cold = makeStation(offline: { true })
        #expect(await cold.loadBangbooDepth(named: "Butler") == .unavailable(offline: true))
        #expect(await cold.loadAgentKit(named: "Nicole") == .unavailable(offline: true))
        #expect(await cold.loadShiyuFrontiers() == .unavailable(offline: true))
    }

    @Test func freshDetailClearsTheOfflineStatusAfterABossReadFails() async {
        let offline = Mutex(true)
        let station = makeStation(offline: { offline.withLock { $0 } })
        await station.loadBossIntel(named: "Dead End Butcher")
        #expect(station.inputs.companion.isOffline)

        offline.withLock { $0 = false }
        let result = await station.loadBangbooDepth(named: "Butler")
        guard case .ready(let board, nil) = result else {
            Issue.record("Expected a fresh Butler reference")
            return
        }
        #expect(board.skills.first?.name == "Tea Break")
        #expect(!station.inputs.companion.isOffline)
    }

    private func makeStation(cache: URL? = nil, now: Date? = nil,
                             offline: @escaping @Sendable () -> Bool = { false }) -> PublicStation {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let session = PublicFixtureProtocol.session { request in
            offline() ? .failure(.notConnectedToInternet) : Self.wiki(request)
        }
        let instant = now ?? self.now
        return PublicStation(services: PublicServices(
            storeFolder: folder, vault: PublicKeychainVault(storage: MemorySecretStorage()),
            session: session, now: { instant }, eventsFeed: PublicEventsFeedClient.feedURL,
            bannersAPI: PublicBannersFeedClient.apiURL, catalogURL: nil, fallbackRegion: .america,
            loadGate: { _ in .open }, saveGate: { _, _ in }, remoteArt: false, cloudKit: .noEntitlement,
            companionCacheDirectory: cache
        ))
    }

    nonisolated private static func wiki(_ request: URLRequest) -> FixtureReply {
        let items = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems } ?? []
        let action = items.first { $0.name == "action" }?.value
        switch action {
        case "expandtemplates":
            let table = items.first { $0.name == "text" }?.value
            switch table {
            case "{{Skill Table/Bangboo|Butler}}":
                return expansion(skillTable([
                    ("Tea Break", "Active Skill", "", "Restores <b>Energy</b>."),
                    ("Personal Butler", "Additional Ability", "",
                     "When there are 2 Victoria Housekeeping Agents: Restores more Energy."),
                    ("Afternoon Dessert", "Bangboo Chain Attack", "", "Deals Physical DMG."),
                ]))
            case "{{Bangboo System Optimization and Stats|Butler}}":
                return expansion("""
                <table><tr><th>Level</th><th>Base HP</th><th>Base ATK</th><th>Base Crit RATE</th></tr>
                <tr><td>50/50</td><td>4,273</td><td>4,012</td><td>50%</td></tr>
                <tr><td>60/60</td><td>5,095</td><td>7,896</td><td>50%</td></tr></table>
                """)
            case "{{Skill Table|Nicole Demara}}":
                return expansion(skillTable([
                    ("Cunning Combo", "Basic Attack", "", "Deals Physical DMG."),
                    ("Speed Demon", "Dodge", "", "Dodges an attack."),
                    ("Emergency Bombard", "Assist", "", "Bombards the target."),
                    ("Sugarcoated Bullet", "Special Attack", "", "Fires an energy field."),
                    ("Ether Shellacking", "Chain Attack", "", "Bombards the target."),
                    ("Mechanical Case", "Core Skill", "Core Passive", "Reduces enemy DEF."),
                    ("Hare of Many Burrows", "Core Skill", "Additional Ability", "Raises Ether DMG."),
                ]))
            default: return .status(404)
            }
        default:
            if items.contains(where: { $0.name == "cmtitle" }) {
                return json(["query": ["categorymembers": [["title": "Shiyu Defense/Critical Node/2026-11-27"]]]])
            }
            switch items.first(where: { $0.name == "titles" })?.value {
            case "Butler":
                return article("Butler", """
                {{Bangboo Infobox|id=54004|name=Butler}}
                {{Skill Table/Bangboo|Butler}}
                {{Bangboo System Optimization and Stats|Butler}}
                """)
            case "Nicole_Demara":
                return article("Nicole Demara", """
                {{Agent Infobox|name=Nicole Demara}}
                {{Skill Table|Nicole Demara}}
                {{Mindscape
                |mindscapeTitle6=Corrupting Energy Field|mindscapeEffect6=Raise CRIT Rate.
                \((1...5).map { "|mindscapeTitle\($0)=Fixture title \($0)|mindscapeEffect\($0)=Fixture effect \($0)." }.joined())
                }}
                """)
            case "Shiyu_Defense/Critical_Node/2026-11-27":
                return article("Shiyu Defense/Critical Node/2026-11-27", """
                {{Event Infobox|time_start=2026-11-27 04:00:00|time_end=2026-12-11 03:59:59}}
                ==1st - 4th Frontiers==
                ===First Frontier===
                {{Shiyu Defense Stage|enemylv=50|ratt1=Fire, Physical|weakness1=Ice|resistance1=Fire
                |t1w1=Light Jaeger|t2w1=Patrolboo}}
                ==Fifth Frontier==
                ===Room 3===
                {{Challenge Stage Table|node=Room 3|eLev=70|eWeak=Wind, Electric|eRes=Physical
                |tarS=Reach 25,000 points|w1=Miasmic - Thracian}}
                """)
            case "Patrolboo":
                return article("Patrolboo", "{{Enemy Infobox|weakness=Fire; Wind|resistance=Ether}}")
            default: return .status(404)
            }
        }
    }

    nonisolated private static func skillTable(_ skills: [(String, String, String, String)]) -> String {
        let rows = skills.map { name, category, subtype, text in
            "<tr><td>\(name)</td><td>\(category)</td><td>\(subtype)</td></tr><tr><td colspan=\"3\">\(text)</td></tr>"
        }
        return """
        <div class="skill-table-container"><table class="wikitable skill-table">
        <tr><th>Name</th><th>Primary Type</th><th>Secondary Type</th></tr>
        \(rows.joined())</table></div>
        """
    }

    nonisolated private static func expansion(_ html: String) -> FixtureReply {
        json(["expandtemplates": ["wikitext": html]])
    }

    nonisolated private static func article(_ title: String, _ markup: String) -> FixtureReply {
        json(["query": ["pages": [["title": title, "revisions": [["*": markup]]]]]])
    }

    nonisolated private static func json(_ payload: [String: Any]) -> FixtureReply {
        .data(try! JSONSerialization.data(withJSONObject: payload))
    }
}
