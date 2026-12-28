import Foundation
import Testing
@testable import StationCore

struct EndgameTests {
    static func agent(_ id: Int, level: Int = 60, _ rarity: Rarity, _ attribute: Attribute, mindscape: Int) -> EndgameAgent {
        EndgameAgent(id: AgentID(id), level: level, rarity: rarity, attribute: attribute, mindscape: mindscape,
                     icon: URL(string: "https://art.fixture.invalid/role-\(id).png"))
    }

    static let yixuan = agent(1371, .s, .fire, mindscape: 1)
    static let electric = agent(1331, .s, .electric, mindscape: 0)
    static let ice = agent(1391, level: 50, .a, .ice, mindscape: 6)
    static let bangboo = EndgameBangboo(id: 53001, level: 60, rarity: .s,
                                        icon: URL(string: "https://art.fixture.invalid/buddy-53001.png"))

    @Test(arguments: ["hadal-info-v1", "hadal-info-v2", "hadal-mem-detail-v2"])
    func reversedCycleWindowsCannotEnterHistory(fixture: String) async throws {
        let response = try Fixture.text("HoYoLAB/\(fixture).json")
            .replacingOccurrences(of: #""month": 12"#, with: #""month": 10"#)
        let server = StubServer { _ in .json(response) }
        let client = HoYoLABFixtures.client(server)
        if fixture == "hadal-mem-detail-v2" {
            #expect(try await client.assaultCycle(for: HoYoLABFixtures.america) == nil)
        } else {
            #expect(try await client.shiyuCycle(for: HoYoLABFixtures.america) == nil)
        }
    }

    @Test func readsTheShiyuV2CycleWithItsCriticalSides() async throws {
        let server = StubServer { _ in HoYoLABFixtures.json("hadal-info-v2") }
        let cycle = try #require(try await HoYoLABFixtures.client(server).shiyuCycle(for: HoYoLABFixtures.america))
        #expect(cycle == ShiyuCycle(
            id: 62031, opens: HoYoLABFixtures.time("2026-11-27T04:00:00-05:00"),
            closes: HoYoLABFixtures.time("2026-12-11T03:59:59-05:00"),
            outcome: .cleared(rating: .s, frontier: 7, score: 21_300), maxScore: 30_000, topRankBasisPoints: 1_250,
            clearSeconds: 512,
            frontiers: [
                .init(number: 4, isCritical: false, rating: .s,
                      clearedAt: HoYoLABFixtures.time("2026-12-02T20:51:40-05:00"),
                      nodes: [.init(score: nil, clearSeconds: 141, team: .init(agents: [Self.yixuan], bangboo: nil))]),
                .init(number: 5, isCritical: true, rating: .s,
                      clearedAt: HoYoLABFixtures.time("2026-12-02T21:14:03-05:00"),
                      nodes: [
                          .init(score: 11_100, clearSeconds: 98, team: .init(agents: [Self.yixuan, Self.ice], bangboo: nil),
                                maxScore: 15_000),
                          .init(score: 10_200, clearSeconds: 124, team: .init(agents: [Self.electric], bangboo: Self.bangboo),
                                maxScore: 15_000),
                      ]),
            ]))
        #expect(cycle.critical?.nodes.map(\.score) == [11_100, 10_200])
        let request = try #require(server.requests.first)
        #expect(request.url.path() == "/event/game_record_zzz/api/zzz/hadal_info_v2")
        #expect(request.query("role_id") == "1000000042")
        #expect(request.query("server") == "prod_gf_us")
        #expect(request.query("schedule_type") == "1")
        #expect(request.query("uid") == nil)
    }

    @Test func readsTheShiyuV1CycleFromItsFloors() async throws {
        let server = StubServer { _ in HoYoLABFixtures.json("hadal-info-v1") }
        let cycle = try #require(try await HoYoLABFixtures.client(server).shiyuCycle(for: HoYoLABFixtures.america,
                                                                                     schedule: .previous))
        #expect(cycle.id == 61021)
        #expect(cycle.outcome == .cleared(rating: .a, frontier: 7, score: nil))
        #expect(cycle.clearSeconds == 402)
        #expect(cycle.frontiers == [
            .init(number: 6, isCritical: false, rating: .s, clearedAt: HoYoLABFixtures.time("2026-12-01T18:40:02-05:00"),
                  nodes: []),
            .init(number: 7, isCritical: true, rating: .a, clearedAt: HoYoLABFixtures.time("2026-12-01T19:02:11-05:00"),
                  nodes: [
                      .init(score: nil, clearSeconds: 201, team: .init(agents: [Self.yixuan], bangboo: Self.bangboo)),
                      .init(score: nil, clearSeconds: nil, team: .init(agents: [Self.electric], bangboo: nil)),
                  ]),
        ])
        #expect(server.requests.first?.query("schedule_type") == "2")
    }

    @Test func shiyuWithoutARatingIsReachedOrNotAttemptedAndWithoutTimesIsNoCycle() async throws {
        let untouched = #"{"retcode":0,"message":"OK","data":{"hadal_ver":"v2","hadal_info_v2":{"zone_id":62031,"#
            + #""hadal_begin_time":{"year":2026,"month":11,"day":27,"hour":4,"minute":0,"second":0},"#
            + #""hadal_end_time":{"year":2026,"month":12,"day":11,"hour":3,"minute":59,"second":59},"#
            + #""pass_fifth_floor":false,"brief":{"cur_period_zone_layer_count":0,"score":0,"rating":"","max_score":0}}}}"#
        let server = StubServer { _ in .json(untouched) }
        let cycle = try #require(try await HoYoLABFixtures.client(server).shiyuCycle(for: HoYoLABFixtures.america))
        #expect(cycle.outcome == .notAttempted)
        #expect(cycle.maxScore == nil)
        #expect(cycle.frontiers.isEmpty)

        let partway = untouched.replacingOccurrences(of: #""cur_period_zone_layer_count":0"#,
                                                     with: #""cur_period_zone_layer_count":5"#)
        let reached = StubServer { _ in .json(partway) }
        #expect(try await HoYoLABFixtures.client(reached).shiyuCycle(for: HoYoLABFixtures.america)?.outcome
            == .reached(frontier: 5))

        let between = #"{"retcode":0,"message":"OK","data":{"hadal_ver":"v2","hadal_info_v2":{"zone_id":0,"#
            + #""hadal_begin_time":null,"hadal_end_time":null,"pass_fifth_floor":false,"brief":null}}}"#
        let quiet = StubServer { _ in .json(between) }
        #expect(try await HoYoLABFixtures.client(quiet).shiyuCycle(for: HoYoLABFixtures.america) == nil)
    }

    @Test func readsTheDeadlyAssaultCycleWithBossesBuffsAndTeams() async throws {
        let server = StubServer { _ in HoYoLABFixtures.json("hadal-mem-detail-v2") }
        let cycle = try #require(try await HoYoLABFixtures.client(server).assaultCycle(for: HoYoLABFixtures.america))
        #expect(cycle == AssaultCycle(
            id: 1023, opens: HoYoLABFixtures.time("2026-11-21T04:00:00-05:00"),
            closes: HoYoLABFixtures.time("2026-12-05T04:00:00-05:00"), stars: 6, score: 14_920,
            runs: [
                .init(boss: "Fixture Boss A", stars: 3, score: 6_050,
                      bossIcon: URL(string: "https://art.fixture.invalid/boss-a.png"),
                      bossArt: URL(string: "https://art.fixture.invalid/boss-a-bg.png"),
                      buffs: [.init(name: "Stun", text: """
                                    Stunned enemies take 25% more damage.
                                    Anomaly damage also increases.
                                    Stacks with other buffs.
                                    """,
                                    icon: URL(string: "https://art.fixture.invalid/buff-stun.png"))],
                      team: .init(agents: [Self.yixuan, Self.electric, Self.ice], bangboo: Self.bangboo),
                      challengedAt: HoYoLABFixtures.time("2026-11-29T20:01:00-05:00")),
                .init(boss: "Fixture Boss B", stars: 2, score: 5_120,
                      challengedAt: HoYoLABFixtures.time("2026-11-29T20:09:00-05:00")),
                .init(boss: "Fixture Boss C", stars: 1, score: 3_750,
                      challengedAt: HoYoLABFixtures.time("2026-11-29T20:17:00-05:00")),
            ],
            topRankBasisPoints: 2_410, rankPercent: 24.1, totalMaxScore: 0, roomMaxScore: 0))
        #expect(AssaultCycle.maxStars == 9)
        #expect(!cycle.hasHard)
        #expect(cycle.hardChallenges.isEmpty)
        let request = try #require(server.requests.first)
        #expect(request.url.path() == "/event/game_record_zzz/api/zzz/hadal_mem_detail_v2")
        #expect(request.query("uid") == "1000000042")
        #expect(request.query("region") == "prod_gf_us")
        #expect(request.query("schedule_type") == "1")
        #expect(request.query("role_id") == nil)
        #expect(request.query("server") == nil)
    }

    @Test func maskedRunCannotExposeBossIdentityThroughRecordedArtwork() async throws {
        let server = StubServer { _ in .json("""
        {"retcode":0,"data":{"zone_id":1024,
          "start_time":{"year":2026,"month":12,"day":2,"hour":4,"minute":0,"second":0},
          "end_time":{"year":2026,"month":12,"day":18,"hour":4,"minute":0,"second":0},
          "list":[{"score":1,"star":0,"boss":[{"name":"Story - ???","icon":"https://example.test/reveal.png",
             "bg_icon":"https://example.test/reveal.png","race_icon":"https://example.test/reveal.png"}]}]}}
        """) }
        let cycle = try await HoYoLABFixtures.client(server).assaultCycle(for: HoYoLABFixtures.america)
        let run = try #require(cycle?.runs.first)
        #expect(run.boss == "Story - ???")
        #expect(run.portraitURL == nil)
        #expect(!String(decoding: try JSONEncoder().encode(run), as: UTF8.self).contains("reveal"))
    }

    @Test func trialBossesResolveCatalogPortraitsWhenLiveArtIsMissing() async throws {
        let response = """
        {"retcode":0,"message":"OK","data":{"zone_id":1024,
          "start_time":{"year":2026,"month":12,"day":2,"hour":4,"minute":0,"second":0},
          "end_time":{"year":2026,"month":12,"day":18,"hour":4,"minute":0,"second":0},
          "list":[{"score":1,"star":0,"boss":[{"name":"Newborn Chain - ???","icon":"","bg_icon":"/missing.png"}]},
                  {"score":2,"star":0,"boss":[{"name":"Phaethon of the Scorched Horizon","race_icon":"https://example.test/race.png"}]},
                  {"score":3,"star":0,"boss":[{"name":"Etheric Other - Truvia","bg_icon":"https://example.test/background.png"}]}]}}
        """
        let server = StubServer { _ in .json(response) }
        let cycle = try #require(try await HoYoLABFixtures.client(server).assaultCycle(for: HoYoLABFixtures.america))
        #expect(cycle.runs.map { $0.portraitURL?.absoluteString } == [
            nil, "https://example.test/race.png", "https://example.test/background.png",
        ])
        let portraits = cycle.runs.map { PublicCatalog.bundled.bossPortrait(named: $0.boss, recordedArt: $0.portraitURL) }
        #expect(portraits.map { $0?.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent } == [
            nil, "Enemy_Phaethon_of_the_Scorched_Horizon.png",
            "Enemy_Etheric_Other_-_Truvia.png",
        ])
        let bosses = cycle.runs.map { PublicCatalog.bundled.endgame.boss(named: $0.boss)?.name }
        #expect(bosses == ["Newborn Chain - ???", "Phaethon of the Scorched Horizon", "Etheric Other - Truvia"])
    }

    @Test func anUnrankedAssaultHasNoRank() async throws {
        let server = StubServer { _ in HoYoLABFixtures.json("hadal-mem-detail-v2-previous") }
        let cycle = try #require(try await HoYoLABFixtures.client(server).assaultCycle(for: HoYoLABFixtures.america,
                                                                                      schedule: .previous))
        #expect(cycle.id == 1022)
        #expect(cycle.topRankBasisPoints == nil)
        #expect(cycle.rankPercent == 0)
        #expect(server.requests.first?.query("schedule_type") == "2")
    }

    @Test func assaultPreservesHardRunsBuffAliasesAndOrderedHTTPSArt() async throws {
        let response = """
        {"retcode":0,"message":"OK","data":{
          "zone_id":1024,
          "start_time":{"year":2026,"month":12,"day":5,"hour":4,"minute":0,"second":0},
          "end_time":{"year":2026,"month":12,"day":19,"hour":4,"minute":0,"second":0},
          "total_score":21000,"total_star":6,"total_max_score":90000,"room_max_score":30000,
          "rank_percent":125,"has_hard":true,"hard_rank_percent":0,
          "list":[{"score":21000,"star":3,"max_score":30000,
            "boss":[{"name":"Mimic","bg_icon":"https://art.fixture.invalid/main.png",
                     "icon":"http://art.fixture.invalid/insecure.png","race_icon":"https://art.fixture.invalid/race.png"},
                    {"name":"Echo","bg_icon":"https://art.fixture.invalid/main.png",
                     "icon":"https://art.fixture.invalid/icon.png","race_icon":"https:relative.png"}],
            "buffer":[{"name":"Surge","desc":"First effect."}],
            "buffs":[{"title":"Surge","text":"First effect."},{"title":"Echo","description":"Second effect."}]}],
          "hard_list":[{"score":36000,"star":3,"max_score":60000,
                        "boss":[{"name":"Hard Mimic","icon":"https://art.fixture.invalid/hard.png"}],
                        "avatar_list":[{"id":1331,"level":60,"rarity":"S","element_type":203,"rank":0,
                                         "role_square_url":"https://art.fixture.invalid/role-1331.png"}],
                        "buddy":{"id":53001,"level":60,"rarity":"S",
                                 "bangboo_rectangle_url":"https://art.fixture.invalid/buddy-53001.png"},
                        "buffer":[{"title":"Pressure","text":"Hard mode effect."}]}]
        }}
        """
        let server = StubServer { _ in .json(response) }
        let cycle = try #require(try await HoYoLABFixtures.client(server).assaultCycle(for: HoYoLABFixtures.america))
        let run = try #require(cycle.runs.first)
        #expect(cycle.rankPercent == 1.25)
        #expect(cycle.topRankBasisPoints == 125)
        #expect(cycle.totalMaxScore == 90_000)
        #expect(cycle.roomMaxScore == 30_000)
        #expect(cycle.hasHard)
        #expect(cycle.hardRankPercent == 0)
        #expect(cycle.hardChallenges.map(\.boss) == ["Hard Mimic"])
        #expect(cycle.hardChallenges.map(\.score) == [36_000])
        #expect(cycle.hardChallenges.map(\.maxScore) == [60_000])
        #expect(cycle.hardChallenges.first?.buffs.map(\.text) == ["Hard mode effect."])
        #expect(cycle.hardChallenges.first?.team == EndgameTeam(agents: [Self.electric], bangboo: Self.bangboo))
        #expect(run.maxScore == 30_000)
        #expect(run.bossIcon?.absoluteString == "http://art.fixture.invalid/insecure.png")
        #expect(run.bossArtCandidates.map(\.absoluteString) == [
            "https://art.fixture.invalid/main.png",
            "https://art.fixture.invalid/icon.png",
            "https://art.fixture.invalid/race.png",
        ])
        #expect(run.buffs == [
            .init(name: "Surge", text: "First effect.", icon: nil),
            .init(name: "Echo", text: "Second effect.", icon: nil),
        ])
        #expect(try JSONDecoder().decode(AssaultCycle.self, from: JSONEncoder().encode(cycle)) == cycle)
    }

    @Test func shiyuKeepsPreClearNodesWithBuffsAndElementalAffinities() async throws {
        let response = """
        {"retcode":0,"message":"OK","data":{"hadal_ver":"v2","hadal_info_v2":{
          "zone_id":62032,
          "hadal_begin_time":{"year":2026,"month":12,"day":11,"hour":4,"minute":0,"second":0},
          "hadal_end_time":{"year":2026,"month":12,"day":25,"hour":4,"minute":0,"second":0},
          "brief":{"cur_period_zone_layer_count":0,"score":0,"rating":""},
          "fourth_layer_detail":{"buffer":{"title":"Fourth floor","text":"Fourth effect."}},
          "fitfh_layer_detail":{
            "buffer":{"title":"Global","text":"Shared effect."},
            "buffs":[{"title":"Second","text":"Another shared effect."}],
            "layer_challenge_info_list":[
              {"layer_id":52,"buffer":{"title":"Right","text":"Right effect."},"avatar_list":[]},
              {"layer_id":51,"score":0,"battle_time":0,"max_score":15000,"avatar_list":[],
               "buffer":{"title":"Left","text":"Left effect."},
               "buffs":[{"title":"Global","text":"Shared effect."}],
               "monster_info":{"level":70,"list":[
                 {"id":501,"name":"Mirage","physics_weakness":0,"fire_weakness":1,"ice_weakness":-1,
                  "elec_weakness":0,"ether_weakness":1},
                 {"id":502,"name":"Wraith","physics_weakness":1,"fire_weakness":0,"ice_weakness":7,
                  "elec_weakness":-1,"ether_weakness":0}
               ]}}
            ]}
        }}}
        """
        let server = StubServer { _ in .json(response) }
        let cycle = try #require(try await HoYoLABFixtures.client(server).shiyuCycle(for: HoYoLABFixtures.america))
        #expect(cycle.outcome == .notAttempted)
        #expect(cycle.frontiers.map(\.number) == [4, 5])
        #expect(cycle.frontiers.first?.buffs.map(\.name) == ["Fourth floor"])
        let critical = try #require(cycle.critical)
        #expect(critical.rating == nil)
        #expect(critical.clearedAt == nil)
        #expect(critical.buffs.map(\.name) == ["Global", "Second", "Left", "Right"])
        #expect(critical.nodes.isEmpty)
        #expect(critical.preClearNodes.map(\.layerID) == [51, 52])
        #expect(critical.preClearNodes.map { $0.buffs.map(\.name) } == [["Left", "Global"], ["Right"]])
        let left = try #require(critical.preClearNodes.first)
        #expect(left.maxScore == 15_000)
        #expect(left.monsters.map(\.name) == ["Mirage", "Wraith"])
        #expect(left.monsters.map(\.level) == [70, 70])
        #expect(left.monsters.map(\.affinities) == [
            [.physical: .neutral, .fire: .weakness, .ice: .resistance, .electric: .neutral, .ether: .weakness],
            [.physical: .weakness, .fire: .neutral, .electric: .resistance, .ether: .neutral],
        ])
        #expect(try JSONDecoder().decode(ShiyuCycle.self, from: JSONEncoder().encode(cycle)) == cycle)
    }

    @Test func serverTimesFollowTheRegionOffset() async throws {
        let asia = GameRole(uid: try #require(GameUID(rawValue: "1300000042")), region: .asia, nickname: "Proxy", level: 38)
        let server = StubServer { _ in HoYoLABFixtures.json("hadal-mem-detail-v2") }
        let cycle = try #require(try await HoYoLABFixtures.client(server).assaultCycle(for: asia))
        #expect(cycle.closes == HoYoLABFixtures.time("2026-12-05T04:00:00+08:00"))
    }

    @Test func cyclesSavedBeforeWave3StillDecode() throws {
        let shiyu = #"{"id":62030,"opens":0,"closes":1209599,"outcome":{"cleared":{"rating":"S+","frontier":7,"score":40300}}}"#
        let assault = #"{"id":1022,"opens":0,"closes":1209600,"stars":6,"score":13550,"#
            + #""runs":[{"boss":"Fixture Boss C","stars":3,"score":6050}]}"#
        let decoder = JSONDecoder()
        #expect(try decoder.decode(ShiyuCycle.self, from: Data(shiyu.utf8)) == ShiyuCycle(
            id: 62030, opens: Date(timeIntervalSinceReferenceDate: 0), closes: Date(timeIntervalSinceReferenceDate: 1_209_599),
            outcome: .cleared(rating: .sPlus, frontier: 7, score: 40_300)))
        #expect(try decoder.decode(AssaultCycle.self, from: Data(assault.utf8)) == AssaultCycle(
            id: 1022, opens: Date(timeIntervalSinceReferenceDate: 0), closes: Date(timeIntervalSinceReferenceDate: 1_209_600),
            stars: 6, score: 13_550, runs: [.init(boss: "Fixture Boss C", stars: 3, score: 6_050)]))
    }

    @Test func savedAssaultRunsDecodeBuffTextAndKeepTheStoredFields() throws {
        let saved = #"""
        {"boss":"Legacy Boss","stars":3,"score":6500,"buffs":[
            {"name":"Surge","text":"<color=#FFFFFF>Anomaly</color> DMG +12.5%.\\nLasts 5s.\nPlain text.",
             "icon":"https://art.fixture.invalid/surge.png"},
            {"name":"Echo","text":"Damage +10% when HP < 50%."}
        ]}
        """#
        let run = try JSONDecoder().decode(AssaultCycle.Run.self, from: Data(saved.utf8))
        #expect(run.buffs.map(\.text) == ["Anomaly DMG +12.5%.\nLasts 5s.\nPlain text.", "Damage +10% when HP < 50%."])
        #expect(run.buffs.map(\.name) == ["Surge", "Echo"])
        #expect(run.buffs.map { $0.icon?.absoluteString } == ["https://art.fixture.invalid/surge.png", nil])
        let encoded = try JSONEncoder().encode(run.buffs)
        let storedBuffs = try #require(JSONSerialization.jsonObject(with: encoded) as? [[String: String]])
        #expect(storedBuffs == [
            ["name": "Surge", "text": "Anomaly DMG +12.5%.\nLasts 5s.\nPlain text.",
             "icon": "https://art.fixture.invalid/surge.png"],
            ["name": "Echo", "text": "Damage +10% when HP < 50%."],
        ])
    }

    @Test func oldEndgameRunsAndNodesKeepTheirFields() throws {
        let assault = """
        {"boss":"Legacy Boss","stars":3,"score":6500,"bossIcon":"https://art.fixture.invalid/old-icon.png",
         "bossArt":"https://art.fixture.invalid/old-art.png"}
        """
        let run = try JSONDecoder().decode(AssaultCycle.Run.self, from: Data(assault.utf8))
        #expect(run.portraitURL?.absoluteString == "https://art.fixture.invalid/old-icon.png")
        #expect(run.bossArtCandidates.map(\.absoluteString) == [
            "https://art.fixture.invalid/old-art.png", "https://art.fixture.invalid/old-icon.png",
        ])
        let shiyu = """
        {"number":5,"isCritical":true,"rating":"S",
         "nodes":[{"score":10000,"clearSeconds":120,"team":{"agents":[]}}]}
        """
        let frontier = try JSONDecoder().decode(ShiyuCycle.Frontier.self, from: Data(shiyu.utf8))
        #expect(frontier.rating == .s)
        #expect(frontier.nodes.map(\.score) == [10_000])
        #expect(frontier.nodes.map(\.clearSeconds) == [120])
        #expect(frontier.nodes.first?.monsters == [])
        #expect(frontier.buffs.isEmpty)
    }
}
