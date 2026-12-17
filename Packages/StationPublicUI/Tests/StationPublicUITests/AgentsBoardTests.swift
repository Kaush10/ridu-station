import Foundation
import StationCore
import StationDesignKit
import Testing
@testable import StationPublicUI

struct AgentsBoardTests {
    private func board(_ scene: PublicFixtureScene) async throws -> AgentsBoard {
        let station = try await openScene(scene)
        await station.readAgents()
        return AgentsBoard(station.inputs)
    }

    @Test func theRosterHeadMatchesPaper() async throws {
        let board = try await board(.agents)

        #expect(board.count == 36)
        #expect(board.averageTier == .s)
        #expect([board.atSixty, board.fifties, board.underFifty] as [Int] == [17, 4, 15])
        let tiers: [BuildGrade.Tier] = [.zero, .god, .sss, .ss, .s, .a, .b]
        #expect(tiers.map { board.count(of: $0) } == [0, 0, 1, 4, 6, 4, 4])
        #expect(board.ungradedCount == 17)
        #expect([board.count(of: Rarity.s), board.count(of: Rarity.a)] as [Int] == [23, 13])
        #expect(board.bangboos.count == 14)
        #expect(board.bangboosAtSixty == 3)
        #expect(board.fullBuilds == 19)
        #expect(board.signatureEngines == AgentsBoard.Share(count: 14, of: 23))
        #expect(board.coreSkillF == AgentsBoard.Share(count: 16, of: 36))
        #expect(board.domain?.name == "Words and Weapons")
        #expect(board.domain?.suits.map(\.agent.name) == ["Yixuan"])
        #expect(board.domain?.suits.map(\.set.name) == ["Yunkui Tales"])
        #expect(board.coming.map(\.name) == ["Sunbringer", "Robin"])
        #expect(board.coming.map(\.opens) == [america(12, 12, 0, 0), america(12, 12, 0, 0)])
    }

    @Test func lostConnectionOnlyPromptsForMissingBuilds() async throws {
        let station = try await openScene(.agents)
        await station.readAgents()
        var inputs = station.inputs
        let uid = try #require(inputs.uid)
        let agent = try #require(inputs.roster?.agents?.value.first { $0.id == AgentID(1371) })
        inputs.archive.roster.recordAgents([agent], for: uid, readAt: inputs.now)
        inputs.agentReads.buildsError = .offline
        let loaded = AgentsBoard(inputs)
        #expect(loaded.agents.first?.build != nil)
        #expect(loaded.buildsFailure(inputs) == nil)

        inputs.archive.roster = .init()
        inputs.archive.roster.recordAgents([agent], for: uid, readAt: inputs.now)
        #expect(AgentsBoard(inputs).buildsFailure(inputs) == .offline)
        let copy = AgentsFormat.buildsError(.offline, singleAgent: true)
        #expect(copy.title == "Build unavailable")
        #expect(copy.action == .retry)
    }

    @Test func starredAgentsLeadAndLeaveTheirLevelSection() async throws {
        let board = try await board(.agents)
        let sections = board.sections(AgentsQuery())

        #expect(sections.map(\.kind) == [AgentsBoard.SectionKind.starred, .level60, .fifties, .underFifty])
        #expect(sections.map(\.agents.count) == [3, 14, 4, 15])
        #expect(sections[0].agents.map(\.name) == ["Yixuan", "Miyabi", "\u{4a}ane"])
        #expect(sections[0].agents.map { $0.tier } == [BuildGrade.Tier.sss, .s, .s])
    }

    @Test func rosterTilesFrameTheCatalogPortraitByItsFaceBox() async throws {
        let station = try await openScene(.agents)
        await station.readAgents()
        var inputs = station.inputs
        inputs.remoteArt = true
        let id = AgentID(rawValue: 1091)
        let agent = try #require(AgentsBoard(inputs).agent(id))
        let build = try #require(BuildBoard(inputs, agent: id))

        guard case let .portrait(art, face) = DeckCard(agent: agent).art else {
            Issue.record("A roster card draws the agent's portrait")
            return
        }
        #expect(art?.absoluteString == "https://enka.network/ui/zzz/IconRole13.png")
        let framing = try #require(AgentArtFraming(face, role: .morph(0)))
        #expect(framing.role == .tile)
        #expect(framing.face == AgentArtFace(x: 0.49, y: 0.18, w: 0.11, top: 0.007))
        let rect = try #require(framing.place(image: CGSize(width: 1268, height: 1716),
                                              frame: CGSize(width: 118, height: 178)))
        #expect(rect.minY + 0.007 * rect.height >= 5.34 - 0.0001)
        #expect(abs(rect.minX + 0.49 * rect.width - 59) < 0.0001)
        #expect(agent.subAttribute?.rawValue == "Frost")
        #expect(build.agent.art?.absoluteString == "https://enka.network/ui/zzz/IconRole13.png")

        inputs.remoteArt = false
        let offlineAgent = try #require(AgentsBoard(inputs).agent(id))
        #expect(DeckCard(agent: offlineAgent).art == .portrait(nil, nil))
        #expect(BuildBoard(inputs, agent: id)?.agent.art == nil)
    }

    @Test func morphProgressSettlesOnTheTileAndAvatarRoles() throws {
        let face = AgentArtFace(x: 0.5, y: 0.2, w: 0.12, top: 0.05)
        #expect(AgentArtFraming(face, role: .morph(0))?.role == .tile)
        #expect(AgentArtFraming(face, role: .morph(1))?.role == .avatar)
        #expect(AgentArtFraming(face, role: .morph(.nan))?.role == .tile)
        #expect(AgentArtFraming(face, role: .morph(0.4))?.isMorphing == true)
        #expect(AgentArtFraming(face, role: .tile)?.cacheName != AgentArtFraming(face, role: .avatar)?.cacheName)
        #expect(AgentArtFraming(AgentArtFace(x: 0.5, y: 0.2, w: 0, top: 0), role: .tile) == nil)
        #expect(AgentArtFraming(nil, role: .tile) == nil)
    }

    @Test func subAttributeTintReplacesItsParent() {
        #expect(Attribute.tint(.ice, sub: CatalogAgent.SubAttribute(rawValue: "Frost")) == AgentsStyle.sampledTint("Frost"))
        #expect(Attribute.ice.tint == AgentsStyle.sampledTint("Ice"))
        #expect(Attribute.tint(.lumiflux) == AgentsStyle.sampledTint("Lumiflux"))
        #expect(Attribute.tint(nil) == PublicColor.muted)
    }

    @Test func monogramsSkipPunctuationBetweenWords() {
        #expect(AgentsPortrait.monogram("Starlight - Billy") == "SB")
        #expect(AgentsPortrait.monogram("Ye Shunguang") == "YS")
        #expect(AgentsPortrait.monogram("Miyabi") == "Mi")
    }

    @Test func headStatusBuildsRosterSpectrumOnlyForUnfilteredAgents() async throws {
        let board = try await board(.agents)
        let status = try #require(AgentsFormat.headStatus(board, query: AgentsQuery(), list: .agents, selected: nil,
                                                          linked: true, reading: false))
        #expect(status.count == 36)
        #expect(status.tiers.count == 36)
        #expect(status.tiers.filter { $0 == .high }.count == 17)
        #expect(status.tiers.filter { $0 == .mid }.count == 4)
        #expect(status.tiers.filter { $0 == .low }.count == 15)
        #expect(status.averageGrade == "S")

        var filtered = AgentsQuery()
        filtered.text = "Miyabi"
        #expect(AgentsFormat.headStatus(board, query: filtered, list: .agents, selected: nil, linked: true, reading: false) == nil)
        #expect(AgentsFormat.headStatus(board, query: AgentsQuery(), list: .bangboos, selected: nil, linked: true, reading: false) == nil)
        #expect(AgentsFormat.headStatus(board, query: AgentsQuery(), list: .agents, selected: 2, linked: true, reading: false) == nil)
    }

    @Test func drawerGradesCountGradedAgentsPerTierAndTheClosestUpgrades() async throws {
        let board = try await board(.agents)
        let grades = board.gradeOverview

        #expect(grades.gradedCount == 19)
        #expect(board.count - board.fullBuilds == 17)
        #expect(grades.averageTier == .s)
        #expect(grades.histogram.map(\.count) == [4, 4, 6, 4, 1, 0, 0])
        #expect(grades.upgradeNext.map { board.agent($0.agentID)?.name } == ["Astra Yao", "Evelyn", "Ju Fufu"])
        #expect(grades.upgradeNext.map(\.currentTier) == [.b, .s, .s])
        #expect(AgentsFormat.rolls(grades.upgradeNext[0].rollsToNextTier) == "<0.1")
        #expect([0.04, 0.1, 2.36].map(AgentsFormat.rolls) == ["<0.1", "0.1", "2.4"])
    }

    @Test func eachGradeHasItsOwnFinish() {
        let palettes = BuildGrade.Tier.allCases.map(\.gradeColors)
        #expect(Set(palettes).count == palettes.count)
        #expect(BuildGrade.Tier.a.gradeColors.first == PublicColor.white)
        #expect(BuildGrade.Tier.god.gradeColors.contains(PublicColor.white))
        #expect(Set(BuildGrade.Tier.zero.gradeColors).count >= 6)
    }
}
