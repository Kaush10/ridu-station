import Foundation
import StationCore
import SwiftUI
import Testing
@testable import StationPublicUI

struct AgentsOnDeckTests {
    private func inputs(_ scene: PublicFixtureScene = .agents, remoteArt: Bool = false) async throws -> PublicInputs {
        let station = try await openScene(scene)
        await station.readAgents()
        var inputs = station.inputs
        inputs.remoteArt = remoteArt
        return inputs
    }

    @Test func theStarredLeadIsOnDeckAsPaperDrawsIt() async throws {
        let inputs = try await inputs()
        let board = AgentsBoard(inputs)
        let deck = try #require(AgentsOnDeck(agentsIn: board, sections: board.sections(AgentsQuery()), inputs: inputs))

        #expect(deck.subject == .agent(AgentID(1371)))
        #expect(deck.kicker == "YUNKUI SUMMIT")
        #expect(deck.name == "Yixuan")
        #expect(deck.tags.map(\.text) == ["Auric Ink", "Rupture"])
        #expect(deck.tags.allSatisfy { $0.icon != nil })
        #expect(deck.position == "★ 1/3")
        #expect(deck.level == "60")
        let grade = AgentsOnDeck.Grade(tier: "SSS", lead: "+3.3", tone: .up, note: "SINCE NOV 18")
        guard case .agent(grade, "M0", let engine) = deck.cells else {
            Issue.record("Expected Yixuan's cells, got \(deck.cells)")
            return
        }
        #expect(engine.label == "SIG")
        #expect(engine.value == "R2")
        #expect(deck.strip == AgentsOnDeck.Strip(lead: "SSS", delta: "+3.3", isDown: false, line: "60 · M0 · R2"))
    }

    @Test func pagingKeepsTheStripAndReturnTabOnTheSelectedFavorite() async throws {
        let inputs = try await inputs()
        let board = AgentsBoard(inputs)
        let sections = board.sections(AgentsQuery())
        let stars = board.starredAgents
        try #require(stars.count == 3)
        for (index, star) in stars.enumerated() {
            let deck = try #require(AgentsOnDeck(agentsIn: board, sections: sections, inputs: inputs, selected: star.id))
            #expect(deck.subject == .agent(star.id))
            #expect(deck.position == "★ \(index + 1)/3")
            #expect(deck.previous == (index > 0 ? .agent(stars[index - 1].id) : nil))
            #expect(deck.next == (index < 2 ? .agent(stars[index + 1].id) : nil))
            #expect(AgentsDeckTab(agentsIn: board, sections: sections, selected: star.id).last == star.name.uppercased())
        }
        let missing = AgentsOnDeck(agentsIn: board, sections: sections, inputs: inputs, selected: AgentID(-1))
        #expect(missing?.subject == .agent(stars[0].id))
    }

    @Test func bangbooPagingUsesItsOwnSelection() async throws {
        let inputs = try await inputs(.agentsBangboos)
        let board = AgentsBoard(inputs)
        let order = AgentsOnDeck.bangboos(board)
        try #require(order.count > 2)
        let second = try #require(AgentsOnDeck(bangboosIn: board, agentSections: board.sections(AgentsQuery()),
                                               inputs: inputs, selected: order[1].id))
        #expect(second.position == "02 / 14")
        #expect(second.previous == .bangboo(order[0].id))
        #expect(second.next == .bangboo(order[2].id))
        #expect(AgentsDeckTab(bangboosIn: board, inputs: inputs, selected: order[1].id).last == second.name.uppercased())
    }

    @Test func withNothingStarredTheFirstAgentInOrderTakesTheDeck() async throws {
        let inputs = try await inputs(.agentsEmptyStarred)
        let board = AgentsBoard(inputs)
        let sections = board.sections(AgentsQuery())
        let deck = try #require(AgentsOnDeck(agentsIn: board, sections: sections, inputs: inputs))

        #expect(board.starredAgents.isEmpty)
        #expect(deck.subject == .agent(try #require(sections.first(where: { $0.kind != .starred })?.agents.first).id))
        #expect(deck.position == "01 / 36")
    }

    @Test func theBangbooOnDeckReadsAsPaperDrawsIt() async throws {
        let inputs = try await inputs(remoteArt: true)
        let board = AgentsBoard(inputs)
        let deck = try #require(AgentsOnDeck(bangboosIn: board, agentSections: board.sections(AgentsQuery()),
                                             inputs: inputs))

        #expect(deck.name == "Penguinboo")
        #expect(deck.kicker == "A-RANK BANGBOO")
        #expect(deck.tags.map(\.text) == ["Ice", "Bangboo"])
        #expect(deck.tags.map { $0.icon != nil } == [true, false])
        #expect(deck.position == "01 / 14")
        #expect(deck.level == "60")
        #expect(deck.art?.host() == "act-upload.hoyoverse.com")
        guard case .bangboo(5, let partners) = deck.cells else {
            Issue.record("Expected Penguinboo at R5, got \(deck.cells)")
            return
        }
        #expect(partners.line == "4 Ice")
        #expect(partners.avatars.count == 2)
        #expect(deck.strip == AgentsOnDeck.Strip(lead: "R5", delta: nil, isDown: false, line: "60 · 4 Ice"))
    }

    @Test func anEmptyAgentsTabStillSwapsBackFromBangboos() {
        let board = AgentsBoard(PublicInputs(now: .now))
        let agents = AgentsDeckTab(agentsIn: board, sections: [])
        #expect(agents.avatars.isEmpty)
        #expect(!agents.linksAccount)
        #expect(AgentsDeckTab(lockedWhileReading: false).linksAccount)
        #expect(!AgentsDeckTab(lockedWhileReading: true).linksAccount)
    }

    @Test func eachTabNamesTheOtherList() async throws {
        let inputs = try await inputs(remoteArt: true)
        let board = AgentsBoard(inputs)
        let sections = board.sections(AgentsQuery())

        let bangboos = AgentsDeckTab(bangboosIn: board, inputs: inputs)
        #expect(bangboos.title == "BANGBOOS")
        #expect(bangboos.line == "14 · 3 AT 60")
        #expect(bangboos.last == "PENGUINBOO")
        #expect(bangboos.avatars.count == 3)
        #expect(bangboos.avatars.allSatisfy { $0.art != nil && $0.face == nil })

        let agents = AgentsDeckTab(agentsIn: board, sections: sections)
        #expect(agents.title == "AGENTS")
        #expect(agents.line == "36 · 17 AT 60")
        #expect(agents.last == "YIXUAN")
        #expect(agents.avatars.count == 3)
        #expect(agents.avatars.first == AgentsOnDeck.Avatar(art: board.agent(AgentID(1371))?.art,
                                                             face: board.agent(AgentID(1371))?.face))
    }

    @Test func anEnkaOnlyReadSaysWhereTheGradeComesFrom() async throws {
        let inputs = try await inputs(.agentsEnkaOnly)
        let board = AgentsBoard(inputs)
        let deck = try #require(AgentsOnDeck(agentsIn: board, sections: board.sections(AgentsQuery()), inputs: inputs))
        guard case .agent(let grade, _, _) = deck.cells else {
            Issue.record("Expected agent cells, got \(deck.cells)")
            return
        }
        #expect(grade == AgentsOnDeck.Grade(tier: "SSS", lead: "Enka", tone: .source, note: "EXACT ROLLS"))
        #expect(deck.strip.delta == nil)
    }

    @Test func aLossSinceTheBaselineReadsDown() async throws {
        let inputs = try await inputs(.agentsDiffRegression)
        let board = AgentsBoard(inputs)
        let deck = try #require(AgentsOnDeck(agentsIn: board, sections: board.sections(AgentsQuery()), inputs: inputs))
        guard case .agent(let grade, _, _) = deck.cells else {
            Issue.record("Expected agent cells, got \(deck.cells)")
            return
        }
        #expect(grade.tone == .down)
        #expect(grade.lead?.hasPrefix("\u{2212}") == true)
        #expect(deck.strip.isDown)
    }

    @Test func anEngineCellReadsSigOnlyForTheAgentsOwnEngine() async throws {
        let inputs = try await inputs()
        let board = AgentsBoard(inputs)
        let engines = board.agents.map { agent -> AgentsOnDeck.Engine? in
            guard case .agent(_, _, let engine) = AgentsOnDeck(agent: agent, position: "", inputs: inputs).cells else {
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
        #expect(AgentsOnDeck(agentsIn: board, sections: board.sections(AgentsQuery()), inputs: inputs) == nil)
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

    @Test func theCRTPowersOnOnTheStoryboardTimeline() {
        func brightness(at time: Double, pace: Double = 1) -> Double {
            1 - KeyframeTimeline(initialValue: 0.0) { AgentsCRTPower.darkness(pace: pace) }.value(time: time)
        }
        let samples = [0.012, 0.036, 0.060, 0.084].map { brightness(at: $0) }
        for (sample, expected) in zip(samples, [0, 0.55, 0.12, 0.85]) {
            #expect(abs(sample - expected) < 0.001)
        }
        #expect(abs(brightness(at: 0.0965) - 0.45) < 0.01)
        #expect(abs(brightness(at: 0.36) - 1) < 0.001)
        #expect(abs(brightness(at: 0.144, pace: 0.25) - 0.55) < 0.001)
        #expect(abs(brightness(at: 1.44, pace: 0.25) - 1) < 0.001)
    }

    @Test func aStalledFrameDelaysThePowerOnInsteadOfSkippingIt() {
        let clock = AgentsCRTClock()
        let start = Date(timeIntervalSince1970: 0)
        var brightness = [1 - clock.darkness(at: start, pace: 1), 1 - clock.darkness(at: start + 0.6, pace: 1)]
        var time = 0.6
        while !clock.isDone {
            time += 0.008
            brightness.append(1 - clock.darkness(at: start + time, pace: 1))
        }
        #expect(brightness[1] == 0)
        for step in [0.55, 0.12, 0.85] {
            #expect(brightness.contains { abs($0 - step) < 0.001 })
        }
        #expect(abs(brightness[brightness.count - 1] - 1) < 0.001)
        #expect(time < 0.6 + 0.4)
    }
}
