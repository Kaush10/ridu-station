import Foundation
import Testing
import StationCore

struct EncounterWikiClientTests {
    @Test func currentRotationUsesTheWikiWindowAndRetainsTrialAndAdversityMechanics() async throws {
        let server = EncounterWikiFixture.server()
        let now = try instant("2026-11-20T11:00:00Z")
        let client = DeadlyAssaultCycleClient(session: server.session, cacheDirectory: cacheDirectory(), now: { now })
        let cycle = try #require(try await client.currentCycle(on: .america))

        #expect(cycle.cycleId == "2026-11-20")
        #expect(cycle.startsAt == (try instant("2026-11-20T09:00:00Z")))
        #expect(cycle.endsAt == (try instant("2026-12-02T19:00:00Z")))
        #expect(cycle.artworkURL?.absoluteString == "https://images.example.test/rotation.png")
        #expect(cycle.selectableBuffs.map(\.name) == ["Polar Charge", "Last Stand"])
        let buff = try #require(cycle.selectableBuffs.first)
        #expect(buff.iconURL?.absoluteString == "https://images.example.test/buff.png")
        #expect(buff.description.paragraphs.count == 2)
        #expect(buff.description.spans.contains {
            $0.text.trimmingCharacters(in: .whitespaces) == "Wind DMG" && $0.style == .highlighted
        })
        #expect(cycle.selectableBuffs.last?.description.text == "Restore 2 Energy.")

        #expect(cycle.stages.map(\.mode) == [.trial, .adversity])
        let trial = try #require(cycle.stages.first)
        #expect(trial.bossName == "Clockwork Sentinel")
        #expect(trial.enemyLevel == 70)
        #expect(trial.weaknesses == [.wind, .ice])
        #expect(trial.resistances == [.physical])
        #expect(trial.suggestedSpecialty == .stun)
        #expect(trial.stageMechanic.paragraphs.count == 2)
        #expect(trial.stageMechanic.text.contains("Counter Pulse"))
        #expect(trial.performanceRule.text == "Break a seal to earn 900 Performance Points.")
        #expect(trial.performanceRule.summary == .triggerAndPayoff(trigger: "Break a seal", payoff: "earn 900 Performance Points."))
        #expect(trial.performanceRule.spans.contains { $0.text == "900 Performance Points" && $0.style == .highlighted })
        #expect(trial.targetScores == [6_000, 14_000, 20_000])
        #expect(cycle.stages.last?.stageMechanic.text == "The field narrows over time.")
        #expect(cycle.stages.last?.performanceRule.text == "")

        let asiaBeforeStart = try instant("2026-11-19T19:59:59Z")
        let earlier = try await client.currentCycle(on: .asia, at: asiaBeforeStart)
        #expect(earlier?.cycleId == "2026-11-06")
        let outsideWikiWindow = try instant("2026-12-02T19:00:01Z")
        let ended = try await client.currentCycle(on: .america, at: outsideWikiWindow)
        #expect(ended == nil)
    }

    @Test func currentAssaultCycleScansAndPersistsTheTopThreePinnedCombinations() async throws {
        let now = try instant("2026-11-20T11:00:00Z")
        let server = EncounterWikiFixture.server()
        let directory = TemporaryFolder()
        let client = DeadlyAssaultCycleClient(session: server.session, cacheDirectory: directory.file("Cache"), now: { now })
        let cycle = try #require(try await client.currentCycle(on: .america))
        let uid = StoreFixtures.uid
        let catalog = PublicCatalog.bundled
        let owned = try [1091, 1131, 1141, 1151, 1161, 1191, 1251, 1311, 1321, 1371, 1391, 1451].map { rawID in
            let id = AgentID(rawID)
            let agent = try #require(catalog.agent(id))
            return HoYoLABAgentSummary(id: id, name: agent.name, level: 60, mindscape: 0, rarity: agent.rarity,
                                       attribute: agent.attribute, specialty: agent.specialty)
        }
        var roster = RosterArchive()
        roster.recordAgents(owned, for: uid, readAt: now)
        let pins: [Int: Set<AgentID>] = [1: [AgentID(1091)], 2: [AgentID(1371)]]
        let allocator = EndgameTeamAllocator()
        let scan = try allocator.scan(assault: cycle, roster: roster[uid], patch: "3.4", pins: pins, scannedAt: now)

        #expect(scan.cycle.id == "2026-11-20")
        #expect(scan.cycle.patch == "3.4")
        #expect(scan.scannedAt == now)
        #expect(scan.mode == .ranked)
        #expect(scan.rooms.map(\.bossName) == ["Clockwork Sentinel", "Integrated - Clockwork Sentinel"])
        #expect(scan.rooms.map(\.bossID) == ["clockworksentinel", "integratedclockworksentinel"])
        #expect(scan.rooms.map(\.pins) == [[AgentID(1091)], [AgentID(1371)]])
        #expect(scan.options.map(\.rank) == [1, 2, 3])
        #expect(Set(scan.options.map(\.teams)).count == 3)
        for option in scan.options {
            #expect(option.teams.map(\.encounterID) == ["1", "2"])
            #expect(Set(option.teams.flatMap(\.agents)).count == 6)
            #expect(option.teams[0].agents.contains(AgentID(1091)))
            #expect(option.teams[1].agents.contains(AgentID(1371)))
        }
        let store = try StationPublicStore(folder: directory.url)
        try await store.update { $0.recordScan(scan, for: uid) }
        let reopened = try StationPublicStore(folder: directory.url)
        #expect(reopened.opening == .loaded)
        #expect(await reopened.archive.scanHistory?.records(for: uid) == [scan])

        let newPins: [Int: Set<AgentID>] = [1: [AgentID(1191)], 2: [AgentID(1371)]]
        let rescan = try allocator.scan(assault: cycle, roster: roster[uid], patch: "3.4", pins: newPins,
                                        scannedAt: now.addingTimeInterval(60))
        try await reopened.update { $0.recordScan(rescan, for: uid) }
        let latest = try StationPublicStore(folder: directory.url)
        let saved = await latest.archive.scanHistory?.records(for: uid)
        #expect(saved == [rescan])
        #expect(saved?.first?.options.map(\.rank) == [1, 2, 3])
        #expect(saved?.first?.options.map { $0.teams[0].agents.contains(AgentID(1191)) } == [true, true, true])
    }

    @Test func joinsBossStatsAndRecentMatchupsUsingTheWikiTitleAndBossName() async throws {
        let server = EncounterWikiFixture.server()
        let directory = cacheDirectory()
        let client = BossIntelClient(session: server.session, cacheDirectory: directory)
        let boss = try await client.boss(named: "Sentinel Prototype")

        #expect(boss.name == "Clockwork Sentinel")
        #expect(boss.faction == "Machinery")
        #expect(boss.type == "Automaton")
        #expect(boss.tier == "Trial Boss")
        #expect(boss.portraitURL?.absoluteString == "https://images.example.test/sentinel.png")
        #expect(boss.weaknesses == [.ice, .wind])
        #expect(boss.resistances == [.physical])
        #expect(boss.elementalResistances == [.physical: 35, .fire: 0, .ice: -20, .electric: 0, .ether: 0])
        #expect(boss.phases.map(\.name) == ["Phase 1", "Phase 2"])
        #expect(boss.phases.map(\.hp) == [12_500, 20_000])
        #expect(boss.phases.map(\.stunDuration) == [15.02, 10])
        #expect(boss.phases.map(\.stunMultiplier) == [150, 200])
        #expect(boss.phases.last?.elementalResistances[.wind] == -25)
        #expect(boss.overview.text == "The sentinel guards the depot.")
        #expect(boss.combatOverview?.text == "Disable its shield to expose the core.")
        #expect(boss.combatOverview?.summary == .triggerAndPayoff(trigger: "Disable its shield", payoff: "expose the core."))

        let cycles = try await DeadlyAssaultCycleClient(session: server.session, cacheDirectory: directory)
            .recentCycles(limit: 2)
        let history = boss.matchupHistory(in: cycles.reversed())
        #expect(history.map(\.cycleId) == ["2026-11-20", "2026-11-06"])
        #expect(history.map(\.stage.bossName) == ["Clockwork Sentinel", "Sentinel Prototype"])
    }

    @Test func maskedEnemyOpensItsWikiArticleAndUsesTheBundledPortrait() async throws {
        let server = EncounterWikiFixture.server()
        let client = BossIntelClient(session: server.session, cacheDirectory: cacheDirectory())
        let boss = try await client.boss(named: "Newborn Chain - ???")
        #expect(boss.wikiTitle == "Newborn Chain - Nameless Kelim")
        #expect(boss.portraitURL?.path().contains("Enemy_Newborn_Chain_-_Nameless_Kelim.png") == true)
    }

    @Test func newClientsKeepTheLastSuccessfulBossAndCycleTimestampsOffline() async throws {
        let server = EncounterWikiFixture.server()
        let directory = cacheDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let offline = StubServer { _ in .failure(.notConnectedToInternet) }
        let first = try instant("2026-11-20T18:00:00Z")
        let later = try instant("2026-12-20T18:00:00Z")
        let onlineClient = BossIntelClient(session: server.session, cacheDirectory: directory, now: { first })
        let offlineClient = BossIntelClient(session: offline.session, cacheDirectory: directory, now: { later })

        let onlineBoss = try await onlineClient.boss(named: "Clockwork Sentinel")
        let cachedBoss = try await offlineClient.boss(named: "Clockwork Sentinel")
        #expect(onlineBoss.phases.last?.hp == 20_000)
        #expect(onlineBoss.savedAt == first)
        #expect(cachedBoss == onlineBoss)
        #expect(cachedBoss.savedAt == first)

        let onlineCycles = DeadlyAssaultCycleClient(session: server.session, cacheDirectory: directory, now: { first })
        let offlineCycles = DeadlyAssaultCycleClient(session: offline.session, cacheDirectory: directory, now: { later })
        let onlineCycle = try await onlineCycles.cycle(id: "2026-11-20")
        let cachedCycle = try await offlineCycles.cycle(id: "2026-11-20")
        #expect(onlineCycle.savedAt == first)
        #expect(cachedCycle == onlineCycle)
        #expect(cachedCycle.savedAt == first)
    }

    @Test func reportsAnInvalidOrMalformedArticleWithoutInventingIntel() async throws {
        let server = EncounterWikiFixture.server()
        let directory = cacheDirectory()
        let cycles = DeadlyAssaultCycleClient(session: server.session, cacheDirectory: directory)
        let bosses = BossIntelClient(session: server.session, cacheDirectory: directory)

        await #expect(throws: EncounterWikiError.invalidCycleID("2026-02-30")) {
            try await cycles.cycle(id: "2026-02-30")
        }
        await #expect(throws: EncounterWikiError.malformedArticle("Deadly Assault/2026-01-01")) {
            try await cycles.cycle(id: "2026-01-01")
        }
        await #expect(throws: EncounterWikiError.missingArticle("Missing Sentinel")) {
            try await bosses.boss(named: "Missing Sentinel")
        }
    }

    @Test func deadlyAssaultLoadBuffsPropagatesCancellationDuringIconLookup() async throws {
        let directory = cacheDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let server = ControlledServer()
        defer { server.unregister() }

        let markup = """
        {{Event Infobox
        |time_start=2026-11-20 04:00:00
        |time_end=2026-12-02 04:00:00
        }}
        ==Buffs==
        {| class="wikitable"
        |-
        | {{Icon|Deadly Assault Buff (ATK)|45}} || Last Stand ||
        * Restore 2 Energy.
        |}
        ==Challenges==
        ===Trial Mode===
        {{Deadly Assault Stage|enemy=Clockwork Sentinel|enemylv=70|mechanics1=Test mechanic.}}
        """
        server.setHandler { request in
            if request.query("prop") == "imageinfo" {
                return nil
            }
            let payload: [String: Any] = [
                "query": ["pages": [["title": "Deadly Assault/2026-11-20", "revisions": [["*": markup]]]]],
            ]
            return .json(200, try! JSONSerialization.data(withJSONObject: payload))
        }

        let client = DeadlyAssaultCycleClient(session: server.session, cacheDirectory: directory)
        let task = Task { try await client.cycle(id: "2026-11-20") }
        try await server.waitForPending(1)

        task.cancel()
        await #expect(throws: CancellationError.self) {
            _ = try await task.value
        }
        try await server.waitForStops(1)
        #expect(server.stopCount >= 1)
    }

    private func instant(_ value: String) throws -> Date {
        try #require(ISO8601DateFormatter().date(from: value))
    }

    private func cacheDirectory() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "encounter-wiki-\(UUID())", directoryHint: .isDirectory)
    }
}

private enum EncounterWikiFixture {
    static func server() -> StubServer {
        StubServer { request in
            if request.query("list") == "categorymembers" {
                let titles = ["Deadly Assault/2026-11-20", "Deadly Assault/2026-11-06", "Deadly Assault"]
                return json(["query": ["categorymembers": titles.map { ["title": $0] }]])
            }
            if request.query("action") == "expandtemplates" {
                let effect = """
                <big>Polar Charge</big><ul><li><span class="text-wind"><b>Wind DMG</b></span> increases.</li><li>Counterattacks earn <b>2 Energy</b>.</li></ul>
                """
                return json(["expandtemplates": ["wikitext": effect, "*": effect]])
            }
            let title = request.query("titles")?.replacingOccurrences(of: "_", with: " ") ?? ""
            if request.query("prop") == "imageinfo" {
                let file = title.hasPrefix("File:") ? String(title.dropFirst(5)) : title
                let names = ["Event Example Rotation.png": "rotation", "Icon Deadly Assault Buff (Stun).png": "buff",
                             "Enemy Clockwork Sentinel.png": "sentinel"]
                if let name = names[file] {
                    return page(request, ["title": title, "imageinfo": [["url": "https://images.example.test/\(name).png"]]])
                }
                return missing(request, title: title)
            }
            switch title {
            case "Deadly Assault/2026-11-20": return article(request, title: title, currentCycle)
            case "Deadly Assault/2026-11-06": return article(request, title: title, previousCycle)
            case "Deadly Assault/2026-01-01": return article(request, title: title, "{{Event Infobox|time_start=unknown}}")
            case "Newborn Chain - Nameless Kelim": return article(request, title: title, "{{Enemy Infobox|weakness=Fire}}")
            case "Clockwork Sentinel", "Sentinel Prototype": return article(request, title: "Sentinel Prototype", boss)
            default: return missing(request, title: title)
            }
        }
    }

    private static func json(_ body: [String: Any]) -> StubReply {
        .json(200, try! JSONSerialization.data(withJSONObject: body))
    }

    private static func page(_ request: RecordedRequest, _ fields: [String: Any]) -> StubReply {
        let pages: Any = request.query("formatversion") == "2" ? [fields] : ["123": fields]
        return json(["query": ["pages": pages]])
    }

    private static func article(_ request: RecordedRequest, title: String, _ markup: String) -> StubReply {
        let revision: [String: Any] = ["*": markup, "slots": ["main": ["content": markup, "*": markup]]]
        return page(request, ["title": title, "revisions": [revision]])
    }

    private static func missing(_ request: RecordedRequest, title: String) -> StubReply {
        let missing: Any = request.query("formatversion") == "2" ? true : ""
        return page(request, ["title": title, "missing": missing])
    }

    private static let currentCycle = """
    {{Event Infobox
    |image=Event Example Rotation.png
    |time_start=2026-11-20 04:00:00
    |time_end=2026-12-02 20:00:00
    |time_end_offset=UTC+1
    }}
    ==Buffs==
    {| class="wikitable"
    |-
    ! Icon !! Effect
    |-
    | {{Icon|Deadly Assault Buff (Stun)|45}}
    | {{Special Effect|Polar Charge}}
    |-
    | {{Icon|Deadly Assault Buff (ATK)|45}} || Last Stand ||
    * Restore {{Color|Green|2 Energy}}.
    |}
    ==Challenges==
    ===Trial Mode: First Challenge===
    {{Deadly Assault Stage
    |enemy=Clockwork Sentinel
    |enemylv=70
    |weakness=Wind, Ice
    |resistance=Physical
    |suggspec=Bring an Agent with the {{Icon|Stun}}{{Color|Buzz|Stun}} specialty.
    |mechanics1=The first attack applies a seal.
    |mechanics2=Use {{Color|Buzz|{{Extra Effect|Counter Pulse}}}} to open it.
    |mechanics3=Break a seal to earn {{Color|Green|900 Performance Points}}.
    |target1=Reach 6,000 points before time expires.
    |target2=Reach 14,000 points before time expires.
    |target3=Reach 20,000 points before time expires.
    }}
    ===Adversity Mode===
    {{Deadly Assault Stage|enemy=Integrated - Clockwork Sentinel|enemylv=70|mechanics1=The field narrows over time.}}
    """

    private static let previousCycle = """
    {{Event Infobox|time_start=2026-11-06 04:00:00|time_end=2026-11-20 04:00:00}}
    ==Challenges==
    ===Second Challenge===
    {{Deadly Assault Stage|enemylv=70|enemy=Sentinel Prototype}}
    """

    private static let boss = """
    {{Enemy Infobox
    |name=Clockwork Sentinel
    |image=<gallery>
    Enemy Clockwork Sentinel.png|Portrait
    </gallery>
    |faction=Machinery
    |type=Automaton
    |tier=Trial Boss
    |weakness=Ice; Wind
    |resistance=Physical
    }}
    ==Enemy Stats==
    ===Phase 1===
    {{Enemy Stats|physical_res=35|ice_res=-20|hp=12500|atk=120|def=60|daze=5000|stun_duration=15.02|stun_multiplier=150}}
    ===Phase 2===
    {{Enemy Stats|physical_res=40|wind_res=-25|hp=20000|atk=140|def=60|daze=6500|stun_duration=10|stun_multiplier=200}}
    ==Current Intel==
    {{Enemy Intel|text=The sentinel guards the [[Signal Depot|depot]].}}
    ==Combat Info==
    {{Description|Disable its '''shield''' to expose the core.}}
    """
}
