import Foundation
import Testing
import StationCore

struct CodexDepthTests {
    @Test(arguments: [
        ("Canonical Agent", "{{Skill Table}}", "Canonical Agent"),
        ("Canonical Agent", "{{Skill Table|}}", "Canonical Agent"),
        ("Canonical Agent", "{{Skill Table|Explicit Agent}}", "Explicit Agent"),
        ("Canonical Agent", "{{Skill Table|[[Unsafe Agent]]}}", nil as String?),
        ("Canonical [Agent]", "{{Skill Table}}", nil as String?),
    ])
    func agentSkillTableUsesTheResolvedTitleUnlessItHasAnExplicitSubject(
        articleTitle: String, table: String, expansionSubject: String?
    ) async throws {
        let server = StubServer { request in
            if request.query("action") == "expandtemplates" {
                guard let expansionSubject, request.query("text") == "{{Skill Table|\(expansionSubject)}}" else {
                    return .json("{}", status: 400)
                }
                return Self.expansion(Self.skill("Fixture Combo", type: "Basic Attack", body: "Deals Physical DMG."))
            }
            if request.query("titles") == "Agent_Alias" {
                return Self.article(articleTitle, "{{Agent Infobox|name=Fixture Agent}}\n\(table)")
            }
            return .json("{}", status: 404)
        }
        let client = AgentKitClient(session: server.session, cacheDirectory: EnkaFixtures.temporaryDirectory())
        let kit = try await client.agent(named: "Agent Alias")
        #expect(kit.skills[.basic]?.name == expansionSubject.map { _ in "Fixture Combo" })
    }

    @Test func bangbooUsesTheResolvedTitleForBareSkillAndStatTables() async throws {
        let server = StubServer { request in
            switch request.query("text") {
            case "{{Skill Table|Fixtureboo}}":
                return Self.expansion(Self.skill("Fixture Skill", type: "Active Skill", body: "Deals Physical DMG."))
            case "{{Bangboo System Optimization and Stats|Fixtureboo}}":
                return Self.expansion("""
                <table><tr><th>Level</th><th>Base HP</th></tr>
                <tr><td>60/60</td><td>1,234</td></tr></table>
                """)
            default: break
            }
            if request.query("titles") == "Bangboo_Alias" {
                return Self.article("Fixtureboo", """
                {{Bangboo Infobox|name=Fixtureboo|rarity=A}}
                {{Skill Table}}
                {{Bangboo System Optimization and Stats}}
                """)
            }
            return .json("{}", status: 404)
        }
        let client = GearCodexClient(cacheDirectory: EnkaFixtures.temporaryDirectory(), session: server.session)
        let entry = try #require(try await client.bangboo(named: "Bangboo Alias", allowCatalogFallback: false))
        #expect(entry.activeSkill?.name == "Fixture Skill")
        #expect(entry.stats?.hp == 1_234)
    }

    @Test func bangboosUseTranscludedSkillsAndMaxLevelStats() async throws {
        let server = StubServer { request in
            switch request.query("text") {
            case "{{Skill Table/Bangboo|Butler}}":
                return Self.expansion("""
                \(Self.skill("Tea Break", type: "Active Skill", body: "Restores <b>Energy</b>.",
                            scaling: "<tr><th></th><th>1</th><th>2</th></tr><tr><th>Energy</th><td>3</td><td>3.2</td></tr><tr><th>Cooldown</th><td colspan=\"2\">24s</td></tr>"))
                \(Self.skill("Personal Butler", type: "Additional Ability",
                            body: "When there's at least 2 '''Victoria Housekeeping Co.''' characters in your squad:<br />Active Skill generates an additional <b>X%</b> Energy.",
                            scaling: """
                            <tr><th></th><th>1</th><th>2</th><th>3</th><th>4</th><th>5</th></tr>
                            <tr><th>Additional Energy (%)</th><td>20</td><td>25</td><td>30</td><td>35</td><td>40</td></tr>
                            """))
                \(Self.skill("Afternoon Dessert", type: "Bangboo Chain Attack", body: "Deals Physical DMG."))
                """)
            case "{{Bangboo System Optimization and Stats|Butler}}":
                return Self.expansion("""
                <table class="wikitable promotion-stats">
                <tr><th>System<br/>Optimization</th><th>Level</th><th>Base<br/>HP</th><th>Base<br/>ATK</th><th>Base<br/>DEF</th><th>Base<br/>Crit RATE</th></tr>
                <tr><td>1/10</td><td>479</td><td>64</td><td>28</td><td>5%</td></tr>
                <tr><td>60/60</td><td>5,095</td><td>7,896</td><td>666</td><td>50.0%</td></tr></table>
                """)
            default: break
            }
            if request.query("cmtitle") == "Category:Combat_Bangboo" {
                return Self.json(["query": ["categorymembers": [["title": "Butler"], ["title": "Fixtureboo"]]]])
            }
            switch request.query("titles") {
            case "Butler":
                return Self.article("Butler", """
                {{Bangboo Infobox|id=54004|name=Butler}}
                {{Skill Table/Bangboo|Butler}}
                {{Bangboo System Optimization and Stats|Butler}}
                """)
            case "Fixtureboo":
                return Self.article("Fixtureboo", "{{Bangboo Infobox|name=Fixtureboo|rarity=A|image=Fixtureboo.png}}")
            case "File:Fixtureboo.png":
                return Self.json(["query": ["pages": [["title": "File:Fixtureboo.png",
                                                        "imageinfo": [["url": "http://images.example.test/image.png"]]]]]])
            default: return .json("{}", status: 404)
            }
        }
        let directory = EnkaFixtures.temporaryDirectory()
        let date = Date(timeIntervalSince1970: 1_000_000)
        let client = GearCodexClient(cacheDirectory: directory, session: server.session, now: { date })
        #expect(try await client.wikiTitles(for: .bangboos) == ["Butler", "Fixtureboo"])
        let butler = try #require(try await client.bangboo(named: "butler"))
        #expect(butler.id == 54004)
        #expect(butler.rarity == .s)
        #expect(butler.iconURL?.scheme == "https")
        #expect(butler.activeSkill?.name == "Tea Break")
        #expect(butler.activeSkill?.description.spans.contains(.init(text: "Energy", style: .highlighted)) == true)
        #expect(butler.activeSkill?.values[2] == "Energy: 3.2\nCooldown: 24s")
        let ability = try #require(butler.additionalAbility)
        #expect(ability.requirement == "When there's at least 2 Victoria Housekeeping Co. characters in your squad")
        #expect(ability.condition?.match == .faction("Victoria Housekeeping Co."))
        #expect(ability.condition?.minimumCounts == [2])
        #expect(ability.effect(atRank: 1).text == "Active Skill generates an additional 20% Energy.")
        #expect(ability.effect(atRank: 5).spans.filter { $0.kind == .variable }.map(\.text) == ["40%"])
        #expect(ability.effect(atRank: nil).text == "Active Skill generates an additional 20–40% Energy.")
        #expect(butler.activeSkill?.cooldown(atLevel: 2) == "24s")
        #expect(butler.chainAttack?.name == "Afternoon Dessert")
        #expect(butler.stats?.hp == 5_095)
        #expect(butler.stats?.critRate == 50)
        #expect(butler.stats?.impact == nil)
        #expect(try await client.bangboo(id: 54004) == butler)

        let unknown = try #require(try await client.bangboo(named: "Fixtureboo"))
        #expect(unknown.name == "Fixtureboo")
        #expect(unknown.rarity == .a)
        #expect(unknown.id == nil)
        #expect(unknown.iconURL == nil)
        #expect(unknown.activeSkill == nil)

        let offline = StubServer { _ in .failure(.notConnectedToInternet) }
        let stale = GearCodexClient(cacheDirectory: directory, session: offline.session, now: { date + 90_000 })
        #expect(try await stale.bangboo(id: 54004)?.savedAt == date)
        #expect(try await stale.bangboo(id: 54004) == butler)
    }

    @Test func agentKitUsesPrimarySkillsAndMindscapeEffects() async throws {
        let server = StubServer { request in
            if request.query("text") == "{{Skill Table|Nicole Demara}}" {
                return Self.expansion("""
                \(Self.skill("Basic Attack: Cunning Combo", type: "Basic Attack",
                            body: """
                            Press <span class="zzw-icon " title="Basic Attack">[[File:Icon Basic Attack.png|24px]]</span> to activate.<br />
                            Deals <b>Physical DMG</b>.
                            """))
                \(Self.skill("Basic Attack: Do As I Please", type: "Basic Attack", body: "A follow-up."))
                \(Self.skill("Dodge: Speed Demon", type: "Dodge", body: "A quick dodge."))
                \(Self.skill("Quick Assist: Emergency Bombard", type: "Assist", subtype: "Quick Assist", body: "Fires a shot."))
                \(Self.skill("Special Attack: Sugarcoated Bullet", type: "Special Attack", body: "Fires an energy field."))
                \(Self.skill("Chain Attack: Ether Shellacking", type: "Chain Attack", body: "Bombards the target."))
                \(Self.skillTable("""
                \(Self.skillRows("Core Passive: Mechanical Case", type: "Core Skill", subtype: "Core Passive", body: "Reduces enemy DEF."))
                \(Self.skillRows("Additional Ability: Hare of Many Burrows", type: "Core Skill", subtype: "Additional Ability",
                                body: "All squad members deal more Ether DMG."))
                """))
                """)
            }
            switch request.query("titles") {
            case "Nicole_Demara":
                return Self.article("Nicole Demara", """
                {{Agent Infobox|name=Nicole Demara|faction=Cunning Hares|image=<gallery>
                Agent Nicole Demara Portrait.png|Portrait
                </gallery>}}
                ==Skills==
                {{Skill Table|Nicole Demara}}
                ==Mindscape Cinema==
                {{Mindscape|mindscapeTitle1=Supercharged Bomb|mindscapeDesc1=Flavor text
                |mindscapeEffect1=Increase '''EX Special Attack''' DMG.
                |mindscapeTitle3=Missing effect
                |mindscapeTitle6=Corrupting Energy Field|mindscapeEffect6=Raise CRIT Rate.}}
                """)
            case "File:Agent Nicole Demara Portrait.png":
                return Self.json(["query": ["pages": [["title": "File:Agent Nicole Demara Portrait.png",
                                                        "imageinfo": [["url": "https://images.example.test/nicole.png"]]]]]])
            case "New_Agent":
                return Self.article("New Agent", "{{Agent Infobox|element=Wind|specialty=Stun|rank=S}}")
            default: return Self.json(["query": ["pages": [["title": "Missing Agent", "missing": true]]]])
            }
        }
        let directory = EnkaFixtures.temporaryDirectory()
        let date = Date(timeIntervalSince1970: 1_000_000)
        let client = AgentKitClient(session: server.session, cacheDirectory: directory, now: { date })
        let kit = try await client.agent(named: "Nicole")
        #expect(kit.name == "Nicole Demara")
        #expect(kit.wikiTitle == "Nicole Demara")
        #expect(kit.faction == "Cunning Hares")
        #expect(kit.attribute == .ether)
        #expect(kit.specialty == .support)
        #expect(kit.rarity == .a)
        #expect(kit.portraitURL?.host() == "images.example.test")
        #expect(Set(kit.skills.keys) == [.basic, .dodge, .assist, .special, .chain])
        #expect(kit.skills[.basic]?.name == "Cunning Combo")
        #expect(kit.skills[.basic]?.description.text == "Press Basic Attack to activate.\n\nDeals Physical DMG.")
        #expect(kit.skills[.assist]?.name == "Emergency Bombard")
        #expect(kit.corePassive?.name == "Mechanical Case")
        #expect(kit.additionalAbility?.name == "Hare of Many Burrows")
        #expect(kit.mindscapes.map(\.level) == [1, 6])
        #expect(kit.mindscapes.first?.description.text == "Increase EX Special Attack DMG.")

        let partial = try await client.agent(named: "New Agent")
        #expect(partial.attribute == .wind)
        #expect(partial.rarity == .s)
        #expect(partial.skills.isEmpty)
        await #expect(throws: EncounterWikiError.missingArticle("Missing Agent")) {
            try await client.agent(named: "Missing Agent")
        }

        let offline = StubServer { _ in .failure(.notConnectedToInternet) }
        let stale = AgentKitClient(session: offline.session, cacheDirectory: directory, now: { date + 700_000 })
        #expect(try await stale.agent(named: "Nicole").savedAt == date)
        #expect(try await stale.agent(named: "Nicole") == kit)
    }

    @Test func kitKeepsOnlyTheVisibleExtraEffectLabel() async throws {
        let server = StubServer { request in
            if request.query("action") == "expandtemplates" {
                return Self.expansion(Self.skill("Dodge Counter: Bloodbloom Oath - Returning Edge",
                    type: "Dodge", subtype: "Dodge Counter", body: """
                    Press <span class="zzw-icon  " title="Basic Attack">[[File:Icon Basic Attack.png|24px|alt=Basic Attack|link=]]</span> during a '''Perfect Dodge''' to activate:<br />
                    Delivers a powerful forward counterattack with the Blood Axe, dealing <span class="text-electric"><b>Electric DMG</b></span>.<br />
                    <span class="custom-tt-wrapper zzw-extra-effect-wrapper toggle-tooltip mw-collapsible mw-made-collapsible mw-collapsed zzw-collapsible">\
                    <span class="mw-collapsible-toggle mw-collapsible-toggle-default mw-collapsible-toggle-collapsed zzw-extra-effect toggle-tooltip">Crimson Inscription</span>\
                    <span class="mw-collapsible-content zzw-extra-effect" style="display:none">\
                    <span class="zzw-extra-effect-header">Crimson Inscription</span>\
                    <span class="zzw-extra-effect-content">Transforms her weapon into a Blood Axe, replacing Claret's attacks with Bloodbloom Oath skills and increasing her CRIT Rate and Gash Buildup Rate.</span>\
                    </span></span> will not end during this skill.<br />Character is invulnerable while using this skill.
                    """))
            }
            return Self.article("Claret Flint", "{{Agent Infobox|name=Claret Flint}}{{Skill Table}}")
        }
        let kit = try await AgentKitClient(session: server.session, cacheDirectory: EnkaFixtures.temporaryDirectory())
            .agent(named: "Claret")
        let move = try #require(kit.moves(in: .dodge).first)
        #expect(move.condition?.text == "Press Basic Attack during a Perfect Dodge to activate")
        #expect(move.effect.paragraphs.map(\.text) == [
            "Delivers a powerful forward counterattack with the Blood Axe, dealing Electric DMG.",
            "Crimson Inscription will not end during this skill.",
            "Character is invulnerable while using this skill.",
        ])
    }

    @Test func kitKeepsSubMovesAndResolvesCoreSkillValues() async throws {
        let server = StubServer { request in
            if request.query("action") == "expandtemplates" {
                return Self.expansion(Self.skillTable([
                    Self.skillRows("Cirrus Strike", type: "Basic Attack", body:
                        "Press Basic Attack to activate:<br />Deals Ether DMG."),
                    Self.skillRows("Cloudstream Strike", type: "Chain Attack", body: "Deals Ether DMG."),
                    Self.skillRows("Ultimate: Qingming Skyshade", type: "Chain Attack", subtype: "Ultimate",
                                   body: "Deals Ether Sheer DMG.", scaling: """
                                   <tr><th></th><th>13 (+2)</th><th>16 (+4)</th></tr>
                                   <tr><th>DMG Multiplier (%)</th><td>3,875.4</td><td>4,380.9</td></tr>
                                   """),
                    Self.skillRows("Auric Ink", type: "Core", subtype: "Core Passive",
                                   body: "Skill DMG increases by <b>X%</b>.", scaling: """
                                   <tr><th></th><th>1</th><th>7</th></tr>
                                   <tr><th>Skill DMG Increase (%)</th><td>30</td><td>60</td></tr>
                                   """),
                ].joined(separator: "\n")))
            }
            return Self.article("Yixuan", """
            {{Agent Infobox|name=Yixuan}}
            {{Skill Table|Yixuan}}
            {{Mindscape|mindscapeTitle3=Learned Technique
            |mindscapeEffect3=Basic Attack, Dodge, Assist, Special Attack, and Chain Attack Lv. +2
            |mindscapeDesc3={{Description|Fate is ever-changing and the path ahead uncertain.}}}}
            """)
        }
        let kit = try await AgentKitClient(session: server.session, cacheDirectory: EnkaFixtures.temporaryDirectory())
            .agent(named: "Yixuan")
        #expect(kit.moves(in: .chain).map(\.name) == ["Cloudstream Strike", "Qingming Skyshade"])
        #expect(kit.moves(in: .chain).last?.levelValues?[16] == "DMG Multiplier (%): 4,380.9")
        #expect(kit.skills[.basic]?.condition?.text == "Press Basic Attack to activate")
        #expect(kit.skills[.basic]?.effect.text == "Deals Ether DMG.")
        #expect(kit.corePassive?.coreEffect(atLevel: 7).text == "Skill DMG increases by 60%.")
        #expect(kit.corePassive?.coreEffect(atLevel: nil).text == "Skill DMG increases by 30–60%.")
        #expect(kit.mindscapes.first?.skillLevelBonus == 2)
        #expect(kit.mindscapes.first?.lore?.pullQuote.text == "Fate is ever-changing and the path ahead uncertain.")
    }

    @Test func shiyuReadsHalfAndRoomFormatsAndLocalizesTheCachedWindow() async throws {
        let server = StubServer { request in
            if request.query("cmtitle") == "Category:Shiyu_Defense" {
                let titles = ["Shiyu Defense/Stable Node", "Shiyu Defense/Critical Node/2026-12-11",
                              "Shiyu Defense/Critical Node/2026-11-27", "Shiyu Defense/Critical Node/2026-11-27"]
                return Self.json(["query": ["categorymembers": titles.map { ["title": $0] }]])
            }
            if request.query("titles")?.contains("|") == true {
                return Self.json(["query": [
                    "redirects": [["from": "Patrolboo", "to": "Airspace Patrolboo"]],
                    "pages": [
                        ["title": "Airspace Patrolboo", "revisions": [["*": "{{Enemy Infobox|weakness=Fire; Wind}}"]]],
                        ["title": "Lahmu", "revisions": [["*": "{{Enemy Infobox|weakness=Ice; Electric|resistance=Physical}}"]]],
                        ["title": "Faun", "revisions": [["*": "{{Enemy Infobox|weakness=Ether|resistance=Fire}}"]]],
                    ],
                ]])
            }
            switch request.query("titles") {
            case "Shiyu_Defense/Critical_Node/2026-11-27":
                return Self.article("Shiyu Defense/Critical Node/2026-11-27", """
                {{Event Infobox|time_start=2026-11-27 04:00:00|time_end=2026-12-11 03:59:59|time_end_offset=UTC+8}}
                ==1st - 4th Frontiers==
                ===Frontier Info===
                * Increase {{Color|Wind|Wind DMG}} by 30%.
                ===Objectives===
                * {{Icon|Objective Rank S}} - '''More than 300s remaining'''
                ===First Frontier===
                {{Shiyu Defense Stage|enemylv=50|ratt1=Fire, Physical|weakness1=Ice|resistance1=Ether
                |t1w2=Heavy Striker, Light Jaeger|t1w1=Light Jaeger, Light Jaeger|t2w1=Patrolboo}}
                ===Second Frontier===
                {{Shiyu Defense Stage|t2w1=Lahmu}}
                ==Fifth Frontier==
                ===Objectives===
                * {{Icon|Objective Rank S}} - '''Get an S-rating in all rooms'''
                ===Room 3===
                {{Challenge Stage Table|node=Room 3|eLev=70|eWeak=Wind, Electric|eRes=Physical|tarS=Reach 25,000 points|w1=Miasmic - Thracian}}
                ===Room 4===
                {{Challenge Stage Table|node=Room 4|w1=Faun}}
                """)
            case "Shiyu_Defense/Critical_Node/2026-12-11":
                return Self.article("Shiyu Defense/Critical Node/2026-12-11", "{{Event Infobox|time_start=soon}}")
            default: return Self.json(["query": ["pages": [["title": "Missing Cycle", "missing": true]]]])
            }
        }
        let directory = EnkaFixtures.temporaryDirectory()
        let now = try #require(ISO8601DateFormatter().date(from: "2026-11-27T11:00:00Z"))
        let client = ShiyuCycleClient(session: server.session, cacheDirectory: directory, now: { now })
        let cycle = try #require(try await client.currentCycle(on: .america))
        #expect(cycle.cycleId == "2026-11-27")
        #expect(cycle.startsAt == ISO8601DateFormatter().date(from: "2026-11-27T09:00:00Z"))
        #expect(cycle.endsAt == ISO8601DateFormatter().date(from: "2026-12-10T19:59:59Z"))
        #expect(cycle.buff?.text == "Increase Wind DMG by 30%.")
        #expect(cycle.stages.map(\.number) == [1, 2, 5])
        #expect(cycle.stages[0].firstHalf?.enemyNames == ["Light Jaeger", "Heavy Striker"])
        #expect(cycle.stages[0].firstHalf?.recommendedAttributes == [.fire, .physical])
        #expect(cycle.stages[0].firstHalf?.weaknesses == [.ice])
        #expect(cycle.stages[0].firstHalf?.resistances == [.ether])
        #expect(cycle.stages[0].secondHalf?.enemyNames == ["Patrolboo"])
        #expect(cycle.stages[0].secondHalf?.weaknesses == [.fire, .wind])
        #expect(cycle.stages[0].targetSRankTimeSeconds == 300)
        #expect(cycle.stages[1].firstHalf == nil)
        #expect(cycle.stages[1].secondHalf?.resistances == [.physical])
        #expect(cycle.stages[2].targetSRankCondition?.text == "Get an S-rating in all rooms")
        #expect(cycle.stages[2].rooms.first?.number == 3)
        #expect(cycle.stages[2].rooms.first?.encounter.weaknesses == [.wind, .electric])
        #expect(cycle.stages[2].rooms.first?.targetSRankCondition?.text == "Reach 25,000 points")
        #expect(cycle.stages[2].rooms.last?.encounter.weaknesses == [.ether])
        #expect(cycle.stages[2].rooms.last?.encounter.resistances == [.fire])
        #expect(try await client.recentCycles().map(\.cycleId) == ["2026-11-27"])

        let offline = StubServer { _ in .failure(.notConnectedToInternet) }
        let stale = ShiyuCycleClient(session: offline.session, cacheDirectory: directory, now: { now + 90_000 })
        let asia = try await stale.cycle(id: "2026-11-27", on: .asia)
        #expect(asia.startsAt == ISO8601DateFormatter().date(from: "2026-11-26T20:00:00Z"))
        #expect(asia.savedAt == now)
        #expect(asia.stages == cycle.stages)
        await #expect(throws: EncounterWikiError.invalidCycleID("2026-02-30")) {
            try await client.cycle(id: "2026-02-30")
        }
        await #expect(throws: EncounterWikiError.malformedArticle("Shiyu Defense/Critical Node/2026-12-11")) {
            try await client.cycle(id: "2026-12-11")
        }
        await #expect(throws: EncounterWikiError.missingArticle("Shiyu Defense/Critical Node/2026-12-25")) {
            try await client.cycle(id: "2026-12-25")
        }
    }

    private static func skill(_ name: String, type: String, subtype: String = "", body: String, scaling: String = "") -> String {
        skillTable(skillRows(name, type: type, subtype: subtype, body: body, scaling: scaling))
    }

    private static func skillRows(_ name: String, type: String, subtype: String = "", body: String, scaling: String = "") -> String {
        let table = scaling.isEmpty ? "" : """
            <div class="zzw-collapsible"><table class="wikitable">\(scaling)</table></div>
            """
        return """
        <tr><td>[[\(name)|\(name)]]</td><td>[[\(type)]]</td><td>\(subtype)</td></tr>
        <tr><td colspan="3">\(body)\(table)</td></tr>
        """
    }

    private static func skillTable(_ rows: String) -> String {
        """
        <div class="skill-table-container"><table class="wikitable skill-table">
        <tr><th>Name</th><th>Primary Type</th><th>Secondary Type</th></tr>
        \(rows)</table></div>
        """
    }

    private static func expansion(_ markup: String) -> StubReply {
        json(["expandtemplates": ["wikitext": markup]])
    }

    private static func article(_ title: String, _ markup: String) -> StubReply {
        json(["query": ["pages": [["title": title, "revisions": [["*": markup]]]]]])
    }

    private static func json(_ payload: [String: Any]) -> StubReply {
        .json(200, try! JSONSerialization.data(withJSONObject: payload))
    }
}
