import Foundation
import StationCore
import SwiftUI
import Testing
@testable import StationPublicUI

struct AgentsOnDeckTests {
    @Test func hiddenDeckControlsPauseGradeLightAndRespectTheParent() {
        struct Probe: View {
            @Environment(\.gradeLightVisible) var visible
            let read: (Bool) -> Void
            var body: some View {
                let _ = read(visible)
                Color.clear.frame(width: 1, height: 1)
            }
        }
        func gradeVisible(shown: Bool, parent: Bool) -> Bool? {
            var visible: Bool?
            let row = Probe { visible = $0 }
                .todayStage(shown, away: TodayDeckCues.bayAway, enter: TodayDeckCues.bayIn, exit: TodayDeckCues.bayOut)
                .environment(\.gradeLightVisible, parent)
            _ = ImageRenderer(content: row).cgImage
            return visible
        }
        #expect(gradeVisible(shown: true, parent: true) == true)
        #expect(gradeVisible(shown: false, parent: true) == false)
        #expect(gradeVisible(shown: true, parent: false) == false)
    }

    private func inputs(_ scene: PublicFixtureScene = .agents, remoteArt: Bool = false) async throws -> PublicInputs {
        let station = try await openScene(scene)
        await station.readAgents()
        var inputs = station.inputs
        inputs.remoteArt = remoteArt
        return inputs
    }

    @Test func specificAgentDisplaysItsOwnBuildAndTags() async throws {
        let inputs = try await inputs()
        let board = AgentsBoard(inputs)
        let deck = try #require(AgentsDeckFaces(board, inputs: inputs, choices: .init(agents: .specific(1371)))[.agents])

        #expect(deck.subject == .agent(AgentID(1371)))
        #expect(deck.kicker == "YUNKUI SUMMIT")
        #expect(deck.name == "Yixuan")
        #expect(deck.tags.map(\.text) == ["Auric Ink", "Rupture"])
        #expect(deck.tags.allSatisfy { $0.icon != nil })
        #expect(deck.level == "60")
        let grade = AgentsOnDeck.Grade(tier: "SSS", lead: "+3.3", tone: .up, note: "SINCE NOV 18")
        guard case .agent(grade, "M0", let engine) = deck.cells else {
            Issue.record("Expected Yixuan's cells, got \(deck.cells)")
            return
        }
        #expect(engine.label == "SIG")
        #expect(engine.value == "R2")
    }

    @Test func automaticChoicesUseRatingsWithOrWithoutStars() async throws {
        for scene in [PublicFixtureScene.agents, .agentsEmptyStarred] {
            let inputs = try await inputs(scene)
            let board = AgentsBoard(inputs)
            let best = try #require(AgentsDeckChoices().agent(in: board, inputs: inputs))
            #expect(best.report?.score == board.agents.compactMap { $0.report?.score }.max())
            let missing = AgentsDeckChoices(agents: .specific(-1))
            #expect(missing.agent(in: board, inputs: inputs)?.id == best.id)
        }
    }

    @Test func choicesIncludeUnstarredAgentsAndKeepBothTabsInSync() async throws {
        let inputs = try await inputs()
        let board = AgentsBoard(inputs)
        let agent = try #require(board.agents.first { !$0.isStarred })
        let bangboo = try #require(AgentsOnDeck.bangboos(board).last)
        let choices = AgentsDeckChoices(agents: .specific(agent.id.rawValue), bangboos: .specific(bangboo.id))
        let uid = try #require(inputs.uid)
        let data = try JSONEncoder().encode([uid: choices])
        let saved = try JSONDecoder().decode([GameUID: AgentsDeckChoices].self, from: data)
        let faces = AgentsDeckFaces(board, inputs: inputs, choices: try #require(saved[uid]))
        #expect(faces[.agents]?.subject == .agent(agent.id))
        #expect(faces[.bangboos]?.subject == .bangboo(bangboo.id))
        #expect(faces.tab(under: .bangboos)?.featured == agent.name.uppercased())
        #expect(faces.tab(under: .agents)?.featured == bangboo.name.uppercased())
    }

    @Test func recentUpgradeRequiresAGainAndPrefersTheNewestEqualGain() {
        let now = Date(timeIntervalSince1970: 1000)
        typealias Upgrade = AgentsDeckChoices.Upgrade
        let before = Upgrade(agent: AgentID(1), gain: 0.15, date: now - 100)
        let smaller = Upgrade(agent: AgentID(2), gain: 0.1, date: now)
        let tied = Upgrade(agent: AgentID(3), gain: 0.15, date: now)
        #expect(AgentsDeckChoices.recentUpgrade([before, smaller]) == before.agent)
        #expect(AgentsDeckChoices.recentUpgrade([tied, before, smaller]) == tied.agent)
        #expect(AgentsDeckChoices.recentUpgrade([Upgrade(agent: AgentID(4), gain: -0.4, date: now)]) == nil)
        #expect(AgentsDeckChoices.recentUpgrade([]) == nil)
    }

    @Test func recentUpgradeUsesTheLastTwoScoredBuildsInsteadOfThePinnedBaseline() async throws {
        var inputs = try await inputs()
        let board = AgentsBoard(inputs)
        let uid = try #require(inputs.uid)
        let miyabi = try #require(board.agent(AgentID(1091))?.build?.value)
        let other = try #require(board.agent(AgentID(1371))?.build?.value)
        let borrowed = try #require(AgentBuild(agentID: miyabi.agentID, source: other.source, level: miyabi.level,
                                               mindscape: miyabi.mindscape, engine: miyabi.engine, discs: other.discs,
                                               skills: miyabi.skills, stats: miyabi.stats))
        let profile = AgentBuildProfiles.standard[miyabi.agentID]
        var history = BuildSnapshotHistory()
        for (index, build) in [miyabi, borrowed, miyabi].enumerated() {
            let snapshot = BuildSnapshot(build: build, grade: DiscGradingEngine.grade(build, profile: profile),
                                         takenAt: Date(timeIntervalSince1970: Double(index)))
            history.record(snapshot, for: uid)
            if index == 0 { try history.pinBaseline(snapshot, for: uid) }
        }
        inputs.archive.builds = history
        let recent = AgentsDeckChoices(agents: .recentUpgrade)
        #expect(AgentsDeckChoices().agent(in: board, inputs: inputs)?.id != miyabi.agentID)
        #expect(recent.agent(in: board, inputs: inputs)?.id == miyabi.agentID)
    }

    @Test func recentUpgradeFallsBackToBestWithoutHistory() async throws {
        var inputs = try await inputs()
        inputs.archive.builds = BuildSnapshotHistory()
        let board = AgentsBoard(inputs)
        let recent = AgentsDeckChoices(agents: .recentUpgrade)
        #expect(recent.agent(in: board, inputs: inputs) == AgentsDeckChoices().agent(in: board, inputs: inputs))
    }

    @Test func theBangbooOnDeckReadsAsPaperDrawsIt() async throws {
        let inputs = try await inputs(remoteArt: true)
        let board = AgentsBoard(inputs)
        let deck = try #require(AgentsDeckFaces(board, inputs: inputs)[.bangboos])

        #expect(deck.name == "Penguinboo")
        #expect(deck.kicker == "A-RANK BANGBOO")
        #expect(deck.tags.map(\.text) == ["Ice", "Bangboo"])
        #expect(deck.tags.map { $0.icon != nil } == [true, false])
        #expect(deck.level == "60")
        #expect(deck.art?.host() == "act-upload.hoyoverse.com")
        guard case .bangboo(5, let partners) = deck.cells else {
            Issue.record("Expected Penguinboo at R5, got \(deck.cells)")
            return
        }
        #expect(partners.line == "4 Ice")
        #expect(partners.avatars.count == 2)
    }

    @Test func bangbooWithoutCatalogIDUsesItsRemotePortraitOnTheCardAndTab() throws {
        var inputs = PublicInputs(now: .now)
        let bangboo = AgentsBoard.Bangboo(id: 99999, name: "Sleepwalkerboo", rarity: .s, level: 60, rank: 5, art: nil)
        let deck = AgentsOnDeck(bangboo: bangboo, agents: [], inputs: inputs)
        let portrait = try #require(deck.art)
        #expect(portrait.host() == "act-webstatic.hoyoverse.com")
        let tab = AgentsDeckTab(bangboosIn: AgentsBoard(inputs), inputs: inputs, order: [bangboo])
        #expect(tab.avatars.first?.art == portrait)
        inputs.remoteArt = false
        #expect(AgentsOnDeck(bangboo: bangboo, agents: [], inputs: inputs).art == nil)
    }

    @Test func anEmptyAgentsTabStillSwapsBackFromBangboos() {
        let board = AgentsBoard(PublicInputs(now: .now))
        let agents = AgentsDeckTab(agentsIn: board, order: [])
        #expect(agents.avatars.isEmpty)
        #expect(!agents.linksAccount)
        #expect(AgentsDeckTab(lockedWhileReading: false).linksAccount)
        #expect(!AgentsDeckTab(lockedWhileReading: true).linksAccount)
    }

    @Test func eachTabNamesTheOtherList() async throws {
        let inputs = try await inputs(remoteArt: true)
        let board = AgentsBoard(inputs)
        let faces = AgentsDeckFaces(board, inputs: inputs)

        let bangboos = try #require(faces.bangbooTab)
        #expect(bangboos.title == "BANGBOOS")
        #expect(bangboos.line == "14 · 3 AT 60")
        #expect(bangboos.featured == "PENGUINBOO")
        #expect(bangboos.avatars.count == 3)
        #expect(bangboos.avatars.allSatisfy { $0.art != nil && $0.face == nil })

        let agents = faces.agentTab
        #expect(agents.title == "AGENTS")
        #expect(agents.line == "36 · 17 AT 60")
        let selected = try #require(faces[.agents])
        #expect(agents.featured == selected.name.uppercased())
        #expect(agents.avatars.first == AgentsOnDeck.Avatar(art: selected.art, face: selected.face))
    }

    @Test func anEnkaOnlyReadSaysWhereTheGradeComesFrom() async throws {
        let inputs = try await inputs(.agentsEnkaOnly)
        let board = AgentsBoard(inputs)
        let deck = try #require(AgentsDeckFaces(board, inputs: inputs, choices: .init(agents: .specific(1371)))[.agents])
        guard case .agent(let grade, _, _) = deck.cells else {
            Issue.record("Expected agent cells, got \(deck.cells)")
            return
        }
        #expect(grade == AgentsOnDeck.Grade(tier: "SSS", lead: "Enka", tone: .source, note: "EXACT ROLLS"))
    }

    @Test func aLossSinceTheBaselineReadsDown() async throws {
        let inputs = try await inputs(.agentsDiffRegression)
        let board = AgentsBoard(inputs)
        let deck = try #require(AgentsDeckFaces(board, inputs: inputs, choices: .init(agents: .specific(1371)))[.agents])
        guard case .agent(let grade, _, _) = deck.cells else {
            Issue.record("Expected agent cells, got \(deck.cells)")
            return
        }
        #expect(grade.tone == .down)
        #expect(grade.lead?.hasPrefix("\u{2212}") == true)
    }

    @Test func anEngineCellReadsSigOnlyForTheAgentsOwnEngine() async throws {
        let inputs = try await inputs()
        let board = AgentsBoard(inputs)
        let engines = board.agents.map { agent -> AgentsOnDeck.Engine? in
            guard case .agent(_, _, let engine) = AgentsOnDeck(agent: agent, inputs: inputs).cells else {
                return nil
            }
            return engine
        }
        #expect(engines.filter { $0?.label == "SIG" }.count == 14)
        let bare = engines.compactMap(\.self).filter { $0.refinement == nil }
        #expect(bare.allSatisfy { $0.label == "ENGINE" && $0.value == "—" && $0.icon == nil })
        let other = try #require(engines.compactMap(\.self).first { !$0.isSignature && $0.refinement != nil })
        #expect(other.label == "ENGINE")
        #expect(other.value.hasPrefix("R"))
    }

    @Test func aColdStartPutsNoKitOnDeck() async throws {
        let inputs = try await inputs(.agentsColdStart)
        let board = AgentsBoard(inputs)
        #expect(!board.kits.isEmpty)
        #expect(AgentsDeckFaces(board, inputs: inputs, choices: .init(agents: .specific(1371)))[.agents] == nil)
    }

    @Test func theDeckPortraitPutsEveryFaceWherePaperPutsYixuans() throws {
        let yixuan = try #require(AgentsOnDeckArtFraming(face: AgentArtFace(x: 0.565, y: 0.1, w: 0.1, top: 0.001)))
        let rect = try #require(yixuan.place(image: CGSize(width: 1268, height: 1716), frame: CGSize(width: 334, height: 184)))
        #expect(abs(rect.width - 254) < 0.001)
        #expect(abs(rect.minX - 108) < 0.001)

        let anby = try #require(AgentsOnDeckArtFraming(face: AgentArtFace(x: 0.693, y: 0.139, w: 0.128, top: 0)))
        let other = try #require(anby.place(image: CGSize(width: 1268, height: 1716), frame: CGSize(width: 334, height: 184)))
        #expect(abs(other.width * 0.128 - 25.4) < 0.001)
        #expect(abs(other.minX + 0.693 * other.width - 251.51) < 0.001)
        #expect(abs(other.minY + 0.139 * other.height - 29) < 0.001)
    }
}
