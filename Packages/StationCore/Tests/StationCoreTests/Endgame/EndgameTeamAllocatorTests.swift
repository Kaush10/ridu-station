import Testing
@testable import StationCore

struct EndgameTeamAllocatorTests {
    private let engine = TeamScoringEngine()

    @Test func unlimitedResultsDoNotRequireSpaceForUnrealizableTeams() throws {
        let roster: Set<AgentID> = [AgentID(1191), AgentID(1141), AgentID(1131)]
        let room = EndgameTeamAllocator.Encounter(id: "one", profile: .init())
        let allocator = EndgameTeamAllocator(scorer: engine)
        for mode in [EndgameTeamAllocator.Mode.ranked, .creative()] {
            let single = try allocator.allocate(roster: roster, encounters: [room], limit: 1, mode: mode)
            #expect(single.source == .strict)
            #expect(try allocator.allocate(roster: roster, encounters: [room], limit: .max, mode: mode) == single)
        }
    }

    @Test func cancelledAllocationDoesNotReturnTeams() async throws {
        let room = EndgameTeamAllocator.Encounter(id: "1", profile: BossMatchupProfile())
        let roster = Set([1091, 1191, 1251].map(AgentID.init(_:)))
        let allocator = EndgameTeamAllocator()
        let active = try allocator.allocate(roster: roster, encounters: [room])
        #expect(active.options.count == 1)
        let cancelled = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try? allocator.allocate(roster: roster, encounters: [room])
        }.value
        #expect(cancelled == nil)
    }

    @Test func reservesPinsAcrossThreeBossesBeforeScoring() throws {
        let roster: Set<AgentID> = Set([
            1051, 1071, 1091, 1131, 1141, 1151, 1161, 1221, 1251, 1311, 1321, 1361, 1371, 1381, 1391, 1411, 1451, 1481,
        ].map(AgentID.init(_:)))
        let firstPin = AgentID(1091)
        let secondPin = AgentID(1371)
        let thirdPin = AgentID(1381)
        let rooms: [EndgameTeamAllocator.Encounter] = [
            .init(id: "Bringer", profile: try #require(engine.boss(named: "Sacrifice - Bringer")), pins: [firstPin]),
            .init(id: "Priest", profile: try #require(engine.boss(named: "Miasma Priest")), pins: [secondPin]),
            .init(id: "Typhon", profile: try #require(engine.boss(named: "Typhon Slugger")), pins: [thirdPin]),
        ]
        let result = try EndgameTeamAllocator(scorer: engine).allocate(roster: roster, encounters: rooms, limit: 4)
        #expect(result.source == .strict)
        #expect(result.options.map(\.rank) == [1, 2, 3, 4])
        #expect(result.options.map(\.score) == result.options.map(\.score).sorted(by: >))
        for option in result.options {
            #expect(option.teams.map(\.encounterID) == ["Bringer", "Priest", "Typhon"])
            #expect(option.teams.flatMap(\.agents).count == 9)
            #expect(Set(option.teams.flatMap(\.agents)).count == 9)
            for (team, room) in zip(option.teams, rooms) {
                #expect(room.pins.isSubset(of: Set(team.agents)))
                #expect(team.breakdown == engine.score(team.agents, against: room.profile))
            }
        }
    }

    @Test func fallbackKeepsFuturePinsAndSharesThinRosterAcrossRooms() throws {
        let ellen = AgentID(1191)
        let yixuan = AgentID(1371)
        let roster: Set<AgentID> = [ellen, yixuan, AgentID(1141), AgentID(1451), AgentID(1311)]
        let rooms: [EndgameTeamAllocator.Encounter] = [
            .init(id: "first", profile: .init(resistances: [.ice]), pins: [ellen]),
            .init(id: "second", profile: .init()),
            .init(id: "third", profile: .init(), pins: [yixuan]),
        ]
        let result = try EndgameTeamAllocator().allocate(roster: roster, encounters: rooms)
        #expect(result.source == .greedyFallback)
        let option = try #require(result.options.first)
        #expect(option.teams.map { $0.agents.count } == [2, 1, 2])
        #expect(option.teams.flatMap(\.agents).count == roster.count)
        #expect(Set(option.teams.flatMap(\.agents)) == roster)
        #expect(option.teams[0].agents.contains(ellen))
        #expect(option.teams[2].agents.contains(yixuan))
        #expect(option.teams[0].breakdown.legality == .lenient)
        #expect(option.teams[0].breakdown.reasons.contains { $0.kind == .resistedCarry })
    }

    @Test func rejectsPinningAnAgentToTwoRooms() {
        let miyabi = AgentID(1091)
        let rooms: [EndgameTeamAllocator.Encounter] = [
            .init(id: "one", profile: .init(), pins: [miyabi]),
            .init(id: "two", profile: .init(), pins: [miyabi]),
        ]
        #expect(throws: EndgameTeamAllocator.InputError.reusedPin(miyabi)) {
            try EndgameTeamAllocator().allocate(roster: [miyabi], encounters: rooms)
        }
    }

    @Test func creativeReturnsTheBestPlanPerArchetypePatternAboveTheFloor() throws {
        let roster = Set([1091, 1131, 1141, 1151, 1161, 1191, 1251, 1311, 1321, 1371, 1391, 1451].map(AgentID.init(_:)))
        let rooms: [EndgameTeamAllocator.Encounter] = [
            .init(id: "upper", profile: .init(weaknesses: [.ice])),
            .init(id: "lower", profile: .init(weaknesses: [.fire, .ether])),
        ]
        let allocator = EndgameTeamAllocator()
        let ranked = try allocator.allocate(roster: roster, encounters: rooms, limit: 1)
        let best = try #require(ranked.options.first)
        let floor = best.score - 40
        let result = try allocator.allocate(roster: roster, encounters: rooms, limit: 10, mode: .creative(scoreFloor: floor))
        let patterns = result.options.map { $0.teams.map(\.breakdown.archetype) }
        #expect(result.source == .strict)
        #expect(result.options.first == best)
        #expect(patterns.count > 1)
        #expect(patterns.count == Set(patterns).count)
        #expect(result.options.allSatisfy { $0.score >= floor && Set($0.teams.flatMap(\.agents)).count == 6 })
        let tooHigh = try allocator.allocate(roster: roster, encounters: rooms, mode: .creative(scoreFloor: best.score + 1))
        #expect(tooHigh.source == .strict)
        #expect(tooHigh.options.isEmpty)
    }

    @Test func unrestrictedCreativeScanBreaksTiesByRoomID() throws {
        let roster = Set([1101, 1261, 1561, 1581, 1601, 1661].map(AgentID.init(_:)))
        let rooms = ["upper", "lower"].map { EndgameTeamAllocator.Encounter(id: $0, profile: .init()) }
        let allocator = EndgameTeamAllocator()
        let result = try allocator.allocate(roster: roster, encounters: rooms, limit: 2, mode: .creative(scoreFloor: .min))
        let first = [1101, 1601, 1661]
        let second = [1261, 1561, 1581]
        let assignments = result.options.map { $0.teams.map { $0.agents.map(\.rawValue) } }
        #expect(assignments == [[first, second], [second, first]])
    }

    @Test func rankedOptionsMatchBruteForceAcrossTwoRooms() throws {
        let ids = [1091, 1131, 1141, 1151, 1161, 1191, 1311, 1321, 1371, 1391, 1451].map(AgentID.init(_:))
        let rooms: [EndgameTeamAllocator.Encounter] = [
            .init(id: "upper", profile: .init(weaknesses: [.ice])),
            .init(id: "lower", profile: .init(weaknesses: [.fire, .ether]), pins: [AgentID(1371)]),
        ]
        var teams: [Set<AgentID>] = []
        for first in ids.indices {
            for second in ids.indices.dropFirst(first + 1) {
                for third in ids.indices.dropFirst(second + 1) {
                    teams.append([ids[first], ids[second], ids[third]])
                }
            }
        }
        let scores = rooms.map { room in
            teams.compactMap { team -> (Set<AgentID>, Int)? in
                let result = engine.score(team.sorted(), against: room.profile)
                guard room.pins.isSubset(of: team), result.legality == .legal else { return nil }
                return (team, result.score)
            }
        }
        let expected = scores[0].flatMap { upper, upperScore in
            scores[1].compactMap { lower, lowerScore in
                upper.isDisjoint(with: lower) ? upperScore + lowerScore : nil
            }
        }
        let allocator = EndgameTeamAllocator(scorer: engine)
        let actual = try allocator.allocate(roster: Set(ids), encounters: rooms, limit: 5)
        #expect(try allocator.allocate(roster: Set(ids.reversed()), encounters: rooms, limit: 5) == actual)
        #expect(actual.options.count == 5)
        #expect(actual.options.map(\.score) == Array(expected.sorted(by: >).prefix(5)))
    }
}
