import Testing
@testable import StationCore

struct AreaPatrolDiscSetsTests {
    @Test func scopeSwitchReranksStagesAndPreservesFlatSetRows() throws {
        var roster = AgentRoster()
        roster.recordAgents([summary(1141), summary(1371, level: 50), summary(1091), summary(1011)],
                            readAt: StoreFixtures.now)
        for id in [1371, 1011, 1031] {
            roster.setStarred(true, agent: AgentID(id))
        }
        let board = AreaPatrolDiscSets(roster: roster, catalog: .bundled)
        let starred = board[.starred]
        let sixty = board[.sixty]

        #expect(board.defaultScope == .starred)
        #expect(starred.agentIDs == [AgentID(1371), AgentID(1011)])
        #expect(sixty.agentIDs == [AgentID(1011), AgentID(1091), AgentID(1141)])
        #expect(starred.stages.prefix(2).map(\.id.rawValue) == ["Words and Weapons", "Hunter and Hound"])
        #expect(sixty.stages.prefix(3).map(\.id.rawValue) == ["Hunter and Hound", "Words and Weapons", "Monster Duet"])
        let starredWords = try #require(starred.stages.first)
        #expect(starredWords.agentIDs == [AgentID(1371), AgentID(1011)])
        #expect(starredWords.rows.map(\.id) == [33100, 33200])
        #expect(starredWords.rows.map(\.agentIDs) == [[AgentID(1371)], [AgentID(1011)]])
        #expect(sixty.rows.first { $0.id == 33200 }?.agentIDs == [AgentID(1011), AgentID(1141)])
        #expect(sixty.rows.first { $0.id == 33100 }?.agentIDs == [])
        #expect(sixty.rows.count == 32)
        #expect(Set(sixty.rows.map(\.id)).count == 32)
    }

    @Test func emptyScopesRetainStagesAndDefaultToSixty() {
        let board = AreaPatrolDiscSets(roster: AgentRoster(), catalog: .bundled)
        #expect(board.defaultScope == .sixty)
        #expect(board[.starred].agentIDs.isEmpty)
        #expect(board[.sixty].agentIDs.isEmpty)
        #expect(board[.sixty].stages.count == 16)
        #expect(board[.sixty].stages.allSatisfy { $0.agentIDs.isEmpty })
        #expect(board[.sixty].stages.map(\.id.rawValue) == board[.sixty].stages.map(\.id.rawValue).sorted())
    }

    @Test func usesBuildLevelWhenTheAccountHasNoRosterReadAndHonorsProfileOverrides() throws {
        let build = try GradingFixtures.build(1371)
        var roster = AgentRoster()
        roster.recordBuild(build, readAt: StoreFixtures.now)
        var profile = try #require(AgentBuildProfiles.standard[build.agentID])
        profile.preferredFourPiece = [33100, 33200]
        let board = AreaPatrolDiscSets(roster: roster, catalog: .bundled,
                                      profiles: AgentBuildProfiles([build.agentID: profile]))
        let stage = try #require(board[.sixty].stages.first)

        #expect(stage.id.rawValue == "Words and Weapons")
        #expect(stage.agentIDs == [AgentID(1371)])
        #expect(stage.rows.map(\.agentIDs) == [[AgentID(1371)], [AgentID(1371)]])
    }

    private func summary(_ id: Int, level: Int = 60) -> HoYoLABAgentSummary {
        HoYoLABAgentSummary(id: AgentID(id), name: "Owned Agent", level: level, mindscape: 0,
                            rarity: nil, attribute: nil, specialty: nil)
    }
}
