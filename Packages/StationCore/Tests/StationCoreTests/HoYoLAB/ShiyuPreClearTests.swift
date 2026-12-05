import Testing
@testable import StationCore

struct ShiyuPreClearTests {
    @Test func unclearedNodeWithMonstersRemainsAvailable() async throws {
        let server = StubServer { _ in
            .json("""
            {
              "retcode": 0, "message": "OK", "data": {
                "hadal_ver": "v2", "hadal_info_v2": {
                  "zone_id": 42,
                  "hadal_begin_time": {"year": 2026, "month": 12, "day": 4, "hour": 4, "minute": 0, "second": 0},
                  "hadal_end_time": {"year": 2026, "month": 12, "day": 18, "hour": 4, "minute": 0, "second": 0},
                  "fitfh_layer_detail": {
                    "layer_challenge_info_list": [
                      {"layer_id": 51, "monster_info": [
                        {"id": 7, "name": "Training Construct", "level": 70, "ice_weakness": 1, "fire_weakness": 0,
                         "elec_weakness": -1, "ether_weakness": 0, "physics_weakness": 1}
                      ]}
                    ]
                  }
                }
              }
            }
            """)
        }
        let cycle = try #require(try await HoYoLABFixtures.client(server).shiyuCycle(for: HoYoLABFixtures.america))
        #expect(cycle.outcome == .notAttempted)
        #expect(cycle.critical?.nodes.isEmpty == true)
        #expect(cycle.critical?.preClearNodes.map(\.layerID) == [51])
        let monster = try #require(cycle.critical?.preClearNodes.first?.monsters.first)
        #expect(monster.level == 70)
        #expect(monster.affinities == [.ice: .weakness, .fire: .neutral, .electric: .resistance, .ether: .neutral,
                                       .physical: .weakness])
    }
}
