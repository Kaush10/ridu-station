#if DEBUG
import Foundation
import StationCore

extension PublicFixtureScene {
    var codexLink: PublicLink {
        switch self {
        case .codex: PublicLink(root: .codex)
        case .codexComingDated: PublicLink(root: .codex, detent: .expanded)
        case .codexOffline: PublicLink(root: .codex, codexSheet: .bossDossier(bossName: "Dead End Butcher", tab: .bossIntel))
        case .endgameAdversity: PublicLink(root: .endgame)
        default: PublicLink(root: .codex)
        }
    }

    func codexSetup(_ setup: inout PublicFixture.Setup) {
        switch self {
        case .codex, .codexComingDated:
            setup.agents = PublicFixture.AgentsSetup()
            setup.endgame = .init()
            if self == .codexComingDated { setup.comingFile = "codex-coming-dated.json" }
            let oneRun = ["06.1", "06.2", "06.3", "06.4", "06.4b", "06.5", "06.5b", "08.11"]
            if let board = CodexDrawerFixture.board, oneRun.contains(board) {
                setup.endgameHistory = PublicFixture.EndgameHistory.none
            } else {
                setup.endgameHistory = .season
            }
            setup.includeAdversity = CodexDrawerFixture.matches("06.6") || CodexDrawerFixture.matches("06.6b")
        case .codexOffline:
            setup.agents = PublicFixture.AgentsSetup()
            setup.endgame = .init()
            setup.endgameHistory = .season
            setup.endgameAfterglow = .sealed
            setup.codexOffline = true
        case .endgameAdversity:
            setup.endgame = .init()
            setup.endgameHistory = .season
            setup.includeAdversity = true
        default:
            break
        }
    }
}

extension PublicFixture {
    nonisolated static let codexCachedAt: Date = {
        let wall = StationStateFixture.current == nil
            ? EventTime.WallClock(year: 2026, month: 12, day: 4, hour: 8, minute: 15, second: 0)!
            : EventTime.WallClock(year: 2026, month: 12, day: 3, hour: 22, minute: 10, second: 0)!
        return wall.instant(atUTCOffset: ServerRegion.america.utcOffsetSeconds)
    }()

    nonisolated static func codexWikiReply(for url: URL, remoteArt: Bool = false) -> FixtureReply? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let items = components.queryItems ?? []
        func query(_ name: String) -> String? {
            items.first { $0.name == name }?.value
        }

        if query("gcmtitle") != nil {
            return .file("banners.json")
        }

        if query("list") == "categorymembers" {
            let category = query("cmtitle")?.replacingOccurrences(of: "_", with: " ") ?? ""
            if category == "Category:Deadly Assault" {
                let titles = ["Deadly Assault/2026-12-07", "Deadly Assault/2026-11-21", "Deadly Assault/2026-11-07"]
                return wikiJSON(["query": ["categorymembers": titles.map { ["title": $0] }]])
            }
            if category == "Category:W-Engines" {
                let titles = ["Deep Sea Visitor", "Hailstorm Shrine", "Qingming Birdcage"]
                return wikiJSON(["query": ["categorymembers": titles.map { ["title": $0] }]])
            }
            if category == "Category:Drive Discs" {
                let titles = ["Branch & Blade Song", "Astral Voice", "Yunkui Tales"]
                return wikiJSON(["query": ["categorymembers": titles.map { ["title": $0] }]])
            }
            return nil
        }

        if query("action") == "expandtemplates" {
            let text = query("text") ?? ""
            if let expansion = drawerWiki[text] {
                return wikiJSON(["expandtemplates": ["wikitext": expansion]])
            }
            let expanded: String
            if CodexDrawerFixture.matches("07.7"), let buff = drawerBuffs.first(where: { text.contains($0.key) }) {
                expanded = "<big>\(buff.key)</big>\(buff.value)"
            } else if text.contains("United Strength") {
                expanded = "<big>United Strength</big><p>When an Agent triggers a <b>Chain Attack</b> or <b>Ultimate</b>, squad <span class=\"text-fire\"><b>DMG</b></span> increases by <b>25%</b> for 15s.</p>"
            } else if text.contains("Sneak Attack") {
                expanded = "<big>Sneak Attack</big><p>When an Agent inflicts an <b>Attribute Anomaly</b>, Anomaly DMG increases by <b>30%</b> and Defense Shred increases by <b>15%</b>.</p>"
            } else if text.contains("Heartcrusher") {
                expanded = "<big>Heartcrusher</big><p>When an enemy enters <b>Stun</b>, the Stun DMG Multiplier increases by <b>35%</b> and Crit DMG increases by <b>20%</b>.</p>"
            } else {
                expanded = "Invalid Input"
            }
            return wikiJSON(["expandtemplates": ["wikitext": expanded, "*": expanded]])
        }

        let title = (query("titles") ?? "").replacingOccurrences(of: "_", with: " ")
        if query("prop") == "imageinfo" {
            if remoteArt, let resolved = buffIconURLs[title] ?? bossPortraitURL(forImageTitle: title) {
                return wikiPage(["title": title, "imageinfo": [["url": resolved]]])
            }
            return wikiPage(["title": title, "missing": ""])
        }

        if CodexDrawerFixture.matches("06.6b"), title == "Clockwork Sentinel" {
            return wikiPage(["title": title, "missing": ""])
        }
        if let markup = drawerWiki[title] ?? wikiArticles[title] {
            return wikiArticle(title: title, markup: markup)
        }
        return wikiPage(["title": title, "missing": ""])
    }

    nonisolated static func seedOfflineCompanionCache(in directory: URL, remoteArt: Bool) async {
        let session = PublicFixtureProtocol.session { request in
            guard let url = request.url else { return nil }
            return codexWikiReply(for: url, remoteArt: remoteArt)
        }
        let savedAt = codexCachedAt
        let cycles = DeadlyAssaultCycleClient(session: session, cacheDirectory: directory, now: { savedAt })
        let bosses = BossIntelClient(session: session, cacheDirectory: directory, now: { savedAt })
        let gear = GearCodexClient(cacheDirectory: directory, session: session, now: { savedAt })

        _ = try? await cycles.recentCycles(limit: 4, on: .america)
        for name in ["Corrupted Overlord Pompey", "Dead End Butcher", "Typhon Destroyer",
                     "Clockwork Sentinel", "Unknown Corruption Complex"] {
            _ = try? await bosses.boss(named: name)
        }
        _ = try? await gear.wEngine(id: 14119)
        _ = try? await gear.wEngine(id: 14109)
        if !CodexDrawerFixture.matches("08.8c") { _ = try? await gear.wEngine(id: 14137) }
        _ = try? await gear.driveDiscSet(id: 32700)
        _ = try? await gear.driveDiscSet(id: 32800)
    }

    nonisolated static func assaultWithAdversityData() -> Data? {
        guard let data = FixtureFiles.data("endgame-assault.json"),
              var root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              var payload = root["data"] as? [String: Any]
        else { return nil }
        let hardRun: [String: Any] = [
            "score": 24800,
            "star": 3,
            "total_star": 3,
            "challenge_time": ["year": 2026, "month": 11, "day": 30, "hour": 19, "minute": 12, "second": 0],
            "boss": [[
                "icon": "https://art.stationpublic.invalid/boss/sentinel-icon.png",
                "name": "Clockwork Sentinel",
                "bg_icon": "https://art.stationpublic.invalid/boss/sentinel.png",
                "race_icon": "",
            ]],
            "buffer": [[
                "icon": "https://art.stationpublic.invalid/buff/stun.png",
                "desc": "When an enemy enters Stun, the Stun DMG Multiplier increases by 35%.",
                "name": "Heartcrusher",
            ]],
            "avatar_list": [
                ["id": 1091, "level": 60, "element_type": 202, "avatar_profession": 3, "rarity": "S", "rank": 0,
                 "role_square_url": "https://art.stationpublic.invalid/role/1091.png", "sub_element_type": 0],
                ["id": 1221, "level": 60, "element_type": 203, "avatar_profession": 3, "rarity": "S", "rank": 0,
                 "role_square_url": "https://art.stationpublic.invalid/role/1221.png", "sub_element_type": 0],
                ["id": 1311, "level": 60, "element_type": 205, "avatar_profession": 4, "rarity": "S", "rank": 0,
                 "role_square_url": "https://art.stationpublic.invalid/role/1311.png", "sub_element_type": 0],
            ],
            "buddy": [
                "id": 53001, "rarity": "A", "level": 60,
                "bangboo_rectangle_url": "https://art.stationpublic.invalid/bangboo/53001.png",
            ],
        ]
        payload["has_hard"] = true
        payload["hard_list"] = [hardRun]
        payload["hard_rank_percent"] = 420
        root["data"] = payload
        return try? JSONSerialization.data(withJSONObject: root, options: [.withoutEscapingSlashes])
    }

    nonisolated private static let buffIconURLs: [String: String] = [
        "File:Icon Deadly Assault Buff (ATK).png": "https://static.wikia.nocookie.net/zenless-zone-zero/images/1/11/Icon_Deadly_Assault_Buff_%28ATK%29.png/revision/latest?cb=20250130111402",
        "File:Icon Deadly Assault Buff (Disorder).png": "https://static.wikia.nocookie.net/zenless-zone-zero/images/f/fb/Icon_Deadly_Assault_Buff_%28Disorder%29.png/revision/latest?cb=20250130111320",
        "File:Icon Deadly Assault Buff (Stun).png": "https://static.wikia.nocookie.net/zenless-zone-zero/images/d/db/Icon_Deadly_Assault_Buff_%28Stun%29.png/revision/latest?cb=20250130111842",
    ]

    nonisolated private static func bossPortraitURL(forImageTitle title: String) -> String? {
        let lower = title.lowercased()
        if lower.contains("pompey") { return officialBossArtURLs["pompey"] }
        if lower.contains("butcher") { return officialBossArtURLs["butcher"] }
        if lower.contains("typhon") { return officialBossArtURLs["typhon"] }
        return nil
    }

    nonisolated private static func wikiJSON(_ body: [String: Any]) -> FixtureReply {
        .data((try? JSONSerialization.data(withJSONObject: body)) ?? Data())
    }

    nonisolated private static func wikiPage(_ fields: [String: Any]) -> FixtureReply {
        wikiJSON(["query": ["pages": ["100": fields]]])
    }

    nonisolated private static func wikiArticle(title: String, markup: String) -> FixtureReply {
        let revision: [String: Any] = ["*": markup, "slots": ["main": ["content": markup, "*": markup]]]
        return wikiPage(["title": title, "revisions": [revision]])
    }

    nonisolated private static let drawerBuffs = [
        "United Strength": """
        <p>Daze dealt to enemies by Agents increases by 20%.</p>
        <p>Agents with the <b>Attack</b> specialty have their ATK increased by 20%. After using <b>Ultimate</b>, their CRIT DMG increases by 50% for 20s. Repeated triggers reset the duration.</p>
        """,
        "Sneak Attack": """
        <p>If there are 2/3 <b>Anomaly</b> specialty Agents in your squad, the whole squad's Anomaly Proficiency increases by 20/50 respectively.</p>
        <p>When an Anomaly specialty Agent deals <b>Attribute Anomaly DMG</b> and triggers a critical hit, Attribute Anomaly DMG dealt by the whole squad increases by 20%, and <b>Fire</b> Attribute Anomaly DMG increases by 10% for 15s; repeated triggers reset the duration.</p>
        """,
        "Heartcrusher": """
        <p><b>Stun</b> specialty Agents' Daze increases by 20%, and Energy generation efficiency increases by 20%.</p>
        <p>After the Agent uses an <b>EX Special Attack</b> or <b>Special Attack</b>, Sharp DMG increases by 30%, and attacks that hit enemies ignore 20% of their <b>Electric RES</b> and <b>Ether RES</b> for 15s; repeated triggers reset the duration.</p>
        """,
    ]

    nonisolated private static let drawerWiki: [String: String] = FixtureFiles.data("codex-drawer-wiki.json")
        .flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]

    nonisolated private static let wikiArticles: [String: String] = [
        "Deadly Assault/2026-12-07": """
        {{Event Infobox
        |time_start=2026-12-07 04:00:00
        |time_end=2026-12-19 04:00:00
        }}
        ==Buffs==
        {| class="wikitable"
        |-
        ! Icon !! Effect
        |-
        | {{Icon|Deadly Assault Buff (ATK)|45}}
        | {{Special Effect|United Strength}}
        |-
        | {{Icon|Deadly Assault Buff (Disorder)|45}}
        | {{Special Effect|Sneak Attack}}
        |-
        | {{Icon|Deadly Assault Buff (Stun)|45}}
        | {{Special Effect|Heartcrusher}}
        |}
        ==Challenges==
        ===Trial Mode: Stage 1===
        {{Deadly Assault Stage
        |enemy=Miasmic Fiend - Unfathomable
        |enemylv=70
        |weakness=Physical
        |resistance=Ice
        |suggspec=Bring an Agent with the {{Icon|Stun}}{{Color|Buzz|Stun}} specialty.
        |mechanics1=When an Agent triggers a {{Color|Buzz|Defensive Assist}}, Miasmic Fiend - Unfathomable takes {{Color|Green|20%}} more Daze for 12s.
        |mechanics2=Parry its heavy cleave to earn {{Color|Green|900 Performance Points}}.
        |target1=Reach 6,000 points.
        |target2=Reach 14,000 points.
        |target3=Reach 20,000 points.
        }}
        ===Trial Mode: Stage 2===
        {{Deadly Assault Stage
        |enemy=Notorious - Marionette
        |enemylv=70
        |weakness=Ether
        |resistance=Fire
        |suggspec=Bring an Agent with the {{Icon|Anomaly}}{{Color|Buzz|Anomaly}} specialty.
        |mechanics1=When an Agent defeats a {{Color|Buzz|Marionette Clone}}, boss DMG taken increases by {{Color|Green|15%}}, stacking up to 3 times.
        |mechanics2=Defeat clones to earn {{Color|Green|1,000 Performance Points}}.
        |target1=Reach 6,000 points.
        |target2=Reach 14,000 points.
        |target3=Reach 20,000 points.
        }}
        ===Trial Mode: Stage 3===
        {{Deadly Assault Stage
        |enemy=Sacrifice - Bringer
        |enemylv=70
        |weakness=Ice
        |resistance=Electric
        |suggspec=Bring an Agent with the {{Icon|Attack}}{{Color|Buzz|Attack}} specialty.
        |mechanics1=When an enemy enters {{Color|Buzz|Stun}}, Ice DMG taken increases by {{Color|Green|25%}}.
        |mechanics2=Interrupt its surge charge to earn {{Color|Green|800 Performance Points}}.
        |target1=Reach 6,000 points.
        |target2=Reach 14,000 points.
        |target3=Reach 20,000 points.
        }}
        """,
        "Deadly Assault/2026-11-21": """
        {{Event Infobox
        |time_start=2026-11-21 04:00:00
        |time_end=2026-12-05 04:00:00
        }}
        ==Buffs==
        {| class="wikitable"
        |-
        ! Icon !! Effect
        |-
        | {{Icon|Deadly Assault Buff (ATK)|45}}
        | {{Special Effect|United Strength}}
        |-
        | {{Icon|Deadly Assault Buff (Disorder)|45}}
        | {{Special Effect|Sneak Attack}}
        |-
        | {{Icon|Deadly Assault Buff (Stun)|45}}
        | {{Special Effect|Heartcrusher}}
        |}
        ==Challenges==
        ===Trial Mode: Stage 1===
        {{Deadly Assault Stage
        |enemy=Corrupted Overlord Pompey
        |enemylv=70
        |weakness=Fire
        |resistance=Electric
        |suggspec=Bring an Agent with the {{Icon|Stun}}{{Color|Buzz|Stun}} specialty.
        |mechanics1=When an Agent triggers a {{Color|Buzz|Defensive Assist}}, Pompey's Fire RES decreases by {{Color|Green|15%}} for 12s.
        |mechanics2=Parry his rush slash to earn {{Color|Green|900 Performance Points}}.
        |target1=Reach 6,000 points.
        |target2=Reach 14,000 points.
        |target3=Reach 20,000 points.
        }}
        ===Trial Mode: Stage 2===
        {{Deadly Assault Stage
        |enemy=Dead End Butcher
        |enemylv=70
        |weakness=Ice
        |resistance=Ether
        |suggspec=Bring an Agent with the {{Icon|Anomaly}}{{Color|Buzz|Anomaly}} specialty.
        |mechanics1=When an Agent triggers {{Color|Buzz|Disorder}}, the Butcher takes {{Color|Green|25%}} more Anomaly DMG for 10s.
        |mechanics2=Trigger Disorder to earn {{Color|Green|1,000 Performance Points}}.
        |target1=Reach 6,000 points.
        |target2=Reach 14,000 points.
        |target3=Reach 20,000 points.
        }}
        ===Trial Mode: Stage 3===
        {{Deadly Assault Stage
        |enemy=Typhon Destroyer
        |enemylv=70
        |weakness=Electric
        |resistance=Fire
        |suggspec=Bring an Agent with the {{Icon|Attack}}{{Color|Buzz|Attack}} specialty.
        |mechanics1=After three consecutive {{Color|Buzz|Defensive Assists}}, Typhon Destroyer enters an impaired state with {{Color|Green|20%}} lower DEF.
        |mechanics2=Impair the mech arms to earn {{Color|Green|800 Performance Points}}.
        |target1=Reach 6,000 points.
        |target2=Reach 14,000 points.
        |target3=Reach 20,000 points.
        }}
        ===Adversity Mode===
        {{Deadly Assault Stage
        |enemy=Clockwork Sentinel
        |enemylv=75
        |weakness=Wind, Ice
        |resistance=Physical
        |suggspec=Bring an Agent with the {{Icon|Stun}}{{Color|Buzz|Stun}} specialty.
        |mechanics1=Break the resonance barrier to expose the core and raise Stun DMG by {{Color|Green|30%}}.
        |mechanics2=Break a seal to earn {{Color|Green|1,200 Performance Points}}.
        |target1=Reach 8,000 points.
        |target2=Reach 16,000 points.
        |target3=Reach 24,000 points.
        }}
        ===Trial Mode: Bonus===
        {{Deadly Assault Stage
        |enemy=Unknown Corruption Complex
        |enemylv=70
        |mechanics1=Destroy its leg cores to trigger heavy Daze buildup.
        |mechanics2=Impair a leg core to earn {{Color|Green|1,000 Performance Points}}.
        |target1=Reach 6,000 points.
        |target2=Reach 14,000 points.
        |target3=Reach 20,000 points.
        }}
        """,
        "Deadly Assault/2026-11-07": """
        {{Event Infobox
        |time_start=2026-11-07 04:00:00
        |time_end=2026-11-21 04:00:00
        }}
        ==Challenges==
        ===Trial Mode: Stage 1===
        {{Deadly Assault Stage|enemy=Typhon Destroyer|enemylv=70|weakness=Electric|resistance=Fire}}
        """,
        "Corrupted Overlord Pompey": """
        {{Enemy Infobox
        |name=Corrupted Overlord Pompey
        |image=Enemy_Corrupted_Overlord_-_Pompey.png
        |faction=Sons of Calydon (Corrupted)
        |type=Ethereal Boss
        |tier=Deadly Boss
        |weakness=Fire
        |resistance=Electric
        }}
        ==Enemy Stats==
        ===Phase 1===
        {{Enemy Stats|physical_res=0|fire_res=-20|ice_res=0|electric_res=20|ether_res=0|hp=28400|atk=195|def=82|daze=6200|stun_duration=12|stun_multiplier=150}}
        ===Phase 2===
        {{Enemy Stats|physical_res=0|fire_res=-20|ice_res=0|electric_res=30|ether_res=0|hp=34200|atk=218|def=82|daze=7400|stun_duration=10|stun_multiplier=175}}
        ==Current Intel==
        {{Enemy Intel|text=Former leader of the Outer Ring biker gang consumed by Ether corruption.}}
        ==Combat Info==
        {{Description|Parry his '''bike charge''' to interrupt his combo and build rapid Daze.}}
        """,
        "Dead End Butcher": """
        {{Enemy Infobox
        |name=Dead End Butcher
        |image=Enemy_Notorious_-_Dead_End_Butcher.png
        |faction=Hollow Raiders
        |type=Ethereal
        |tier=Notorious Boss
        |weakness=Ice
        |resistance=Ether
        }}
        ==Enemy Stats==
        ===Phase 1===
        {{Enemy Stats|physical_res=0|fire_res=0|ice_res=-20|electric_res=0|ether_res=40|hp=24600|atk=176|def=78|daze=5400|stun_duration=15|stun_multiplier=150}}
        ===Phase 2===
        {{Enemy Stats|physical_res=10|fire_res=0|ice_res=-25|electric_res=0|ether_res=40|hp=31800|atk=210|def=78|daze=6800|stun_duration=12|stun_multiplier=200}}
        ==Current Intel==
        {{Enemy Intel|text=An apex Ethereal lurking in the deepest metro tunnels of the Dead End Hollow.}}
        ==Combat Info==
        {{Description|Counter its '''four-arm flurry''' to shorten recovery and open a sustained Stun window.}}
        """,
        "Typhon Destroyer": """
        {{Enemy Infobox
        |name=Typhon Destroyer
        |image=Enemy_Autonomous_Assault_Unit_-_Typhon_Destroyer.png
        |faction=Autonomous Defense
        |type=Machine
        |tier=Heavy Boss
        |weakness=Electric
        |resistance=Fire
        }}
        ==Enemy Stats==
        ===Phase 1===
        {{Enemy Stats|physical_res=0|fire_res=20|ice_res=0|electric_res=-20|ether_res=0|hp=26900|atk=188|def=94|daze=5900|stun_duration=10|stun_multiplier=200}}
        ==Current Intel==
        {{Enemy Intel|text=Heavy artillery walker upgraded with electrified charge cannons.}}
        ==Combat Info==
        {{Description|Parry its '''triple slam''' to force an immediate impair window.}}
        """,
        "Clockwork Sentinel": """
        {{Enemy Infobox
        |name=Clockwork Sentinel
        |faction=Machinery
        |type=Automaton
        |tier=Adversity Boss
        |weakness=Wind; Ice
        |resistance=Physical
        }}
        ==Enemy Stats==
        ===Phase 1===
        {{Enemy Stats|physical_res=35|fire_res=0|ice_res=-20|electric_res=0|ether_res=0|wind_res=-25|hp=31500|atk=214|def=88|daze=6400|stun_duration=15|stun_multiplier=175}}
        ==Current Intel==
        {{Enemy Intel|text=An experimental sentinel engineered for high-pressure Adversity encounters.}}
        ==Combat Info==
        {{Description|Disable its '''resonance shield''' to expose the central core.}}
        """,
        "Unknown Corruption Complex": """
        {{Enemy Infobox
        |name=Unknown Corruption Complex
        |faction=Belobog Heavy Industries
        |type=Corrupted Machine
        |tier=Notorious Boss
        }}
        ==Enemy Stats==
        ===Phase 1===
        {{Enemy Stats|physical_res=0|fire_res=0|ice_res=0|electric_res=0|ether_res=0|hp=29100|atk=182|def=80|daze=6100|stun_duration=12|stun_multiplier=150}}
        ==Current Intel==
        {{Enemy Intel|text=A massive construction machine fused with Hollow Ether crystals.}}
        ==Combat Info==
        {{Description|Break its '''stabilizer legs''' to topple the chassis and deal massive Daze.}}
        """,
        "Miasmic Fiend - Unfathomable": """
        {{Enemy Infobox
        |name=Miasmic Fiend - Unfathomable
        |faction=Hollow Raiders
        |type=Ethereal
        |tier=Heavy Boss
        |weakness=Physical
        |resistance=Ice
        }}
        ==Enemy Stats==
        ===Phase 1===
        {{Enemy Stats|physical_res=-20|fire_res=0|ice_res=20|electric_res=0|ether_res=0|hp=25400|atk=184|def=84|daze=5600|stun_duration=12|stun_multiplier=150}}
        ==Current Intel==
        {{Enemy Intel|text=Armored Ethereal knight wielding a greatsword and shield.}}
        ==Combat Info==
        {{Description|Parry its '''heavy cleave''' to break guard and accelerate Daze.}}
        """,
        "Notorious - Marionette": """
        {{Enemy Infobox
        |name=Notorious - Marionette
        |faction=Hollow Raiders
        |type=Ethereal
        |tier=Notorious Boss
        |weakness=Ether
        |resistance=Fire
        }}
        ==Enemy Stats==
        ===Phase 1===
        {{Enemy Stats|physical_res=0|fire_res=20|ice_res=0|electric_res=0|ether_res=-20|hp=27200|atk=190|def=76|daze=5800|stun_duration=15|stun_multiplier=150}}
        ==Current Intel==
        {{Enemy Intel|text=Twin ballet Ethereals that summon fragile echoes mid-fight.}}
        ==Combat Info==
        {{Description|Clear '''Marionette Clones''' to stack vulnerability before Stun.}}
        """,
        "Sacrifice - Bringer": """
        {{Enemy Infobox
        |name=Sacrifice - Bringer
        |faction=Autonomous Defense
        |type=Machine
        |tier=Heavy Boss
        |weakness=Ice
        |resistance=Electric
        }}
        ==Enemy Stats==
        ===Phase 1===
        {{Enemy Stats|physical_res=0|fire_res=0|ice_res=-20|electric_res=25|ether_res=0|hp=26500|atk=196|def=90|daze=6000|stun_duration=10|stun_multiplier=200}}
        ==Current Intel==
        {{Enemy Intel|text=Heavy armored unit fortified against Electric overload.}}
        ==Combat Info==
        {{Description|Interrupt its '''surge charge''' with Defensive Assist to trigger Stun.}}
        """,
        "Deep Sea Visitor": """
        {{W-Engine Infobox
        |id=14119
        |name=Deep Sea Visitor
        |base_stat=48-713
        |adv_stat=9.6%-24%
        |adv_stat_name=CRIT Rate
        |effect_name=Lord of Seas
        |eff_att1=Ice DMG
        |eff_att2=CRIT Rate on Basic hit
        |effect=Increases {{Color|Ice|Ice DMG}} by {{Color|Green|(var1)%}}. When hitting an enemy with a Basic Attack, the equipper's CRIT Rate increases by {{Color|Green|(var2)%}} for 8s. When dealing Ice DMG with a Dash Attack, the equipper's CRIT Rate increases by an additional {{Color|Green|(var2)%}} for 15s.
        |eff_var1_u1=25
        |eff_var1_u2=31.5
        |eff_var1_u3=38
        |eff_var1_u4=44.5
        |eff_var1_u5=50
        |eff_var2_u1=10
        |eff_var2_u2=12.5
        |eff_var2_u3=15
        |eff_var2_u4=17.5
        |eff_var2_u5=20
        }}
        """,
        "Hailstorm Shrine": """
        {{W-Engine Infobox
        |id=14109
        |name=Hailstorm Shrine
        |base_stat=50-743
        |adv_stat=9.6%-24%
        |adv_stat_name=CRIT Rate
        |effect_name=Frostbite Verdict
        |effect=Increases CRIT DMG by {{Color|Green|(var1)%}}. When using an EX Special Attack or triggering Attribute Anomaly, Ice DMG increases by {{Color|Green|(var2)%}}, stacking up to 2 times for 15s.
        |eff_var1_u1=50
        |eff_var1_u2=57.5
        |eff_var1_u3=65
        |eff_var1_u4=72.5
        |eff_var1_u5=80
        |eff_var2_u1=20
        |eff_var2_u2=23
        |eff_var2_u3=26
        |eff_var2_u4=29
        |eff_var2_u5=32
        }}
        """,
        "Branch & Blade Song": """
        {{Drive Disc Infobox
        |id=32700
        |2pcBonus=CRIT DMG +{{Color|Green|16%}}.
        |4pcBonus=When Anomaly Mastery is 115 or higher, the equipper's CRIT DMG increases by {{Color|Green|30%}}. When any squad member applies Freeze or triggers Shatter, the equipper's CRIT Rate increases by {{Color|Green|12%}} for 15s.
        |source1=[[Monster Duet|Monster Duet]]
        }}
        {{Description|A song in six movements, recorded in the quiet after the last train left the station.}}
        ==Partition One==
        A single note carries down the platform.
        ==Partition Two==
        The strings pick up the rhythm of the wheels.
        ==Partition Three==
        A second voice answers from the next carriage.
        ==Partition Four==
        The melody disappears into the tunnel.
        ==Partition Five==
        Daylight returns with the chorus.
        ==Partition Six==
        The last note fades as the doors open.
        """,
        "Astral Voice": """
        {{Drive Disc Infobox
        |id=32800
        |2pcBonus=ATK +{{Color|Green|10%}}.
        |4pcBonus=Whenever any squad member enters the field using a Quick Assist, all squad members gain 1 stack of Astral, up to 3 stacks. Each stack increases Quick Assist DMG by {{Color|Green|8%}} for 15s.
        |source1=[[Monster Duet|Monster Duet]]
        }}
        """,
    ]
}
#endif
