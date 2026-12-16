import StationCore
import SwiftUI
import Testing
@testable import StationPublicUI

struct GlyphRecoveryTests {
    @Test func standaloneDisplayFillsTheProposedWidthAtTheCallersHeight() {
        let display = StationGlyphDisplay(systemName: "icloud.and.arrow.down").frame(height: 104)
        let renderer = ImageRenderer(content: display)
        renderer.proposedSize = ProposedViewSize(width: 338, height: nil)
        var result = CGSize.zero
        renderer.render { size, _ in result = size }
        #expect(result == CGSize(width: 338, height: 104))
    }

    @Test func bangbooMissNamesTheSearchedListAndOffersRecovery() throws {
        let surface = BangbooSearchSurface(bangboos: PublicCatalog.bundled.bangboos, remoteArt: false)
        var query = AgentSearchQuery(text: "zzz")
        let card = try #require(surface.suggestions(for: query).recovery)
        #expect(card.copy(for: query).title == "No Bangboos match “zzz”")
        query.apply(try #require(card.actions.first).action)
        #expect(query == AgentSearchQuery())
    }

    @Test func nameMissOffersSpellingHelpAndClearsOnlyOnRequest() throws {
        let surface = AgentSearchSurface(agents: PublicCatalog.bundled.agents, remoteArt: false)
        var query = AgentSearchQuery(text: " lunna ")
        let card = try #require(surface.suggestions(for: query).recovery)
        let copy = card.copy(for: query)
        #expect(copy.title == "No agents match “lunna”")
        #expect(copy.detail == "Try a shorter name or check the spelling.")
        #expect(card.fixes.isEmpty)
        #expect(query.text == " lunna ")
        query.apply(try #require(card.actions.first).action)
        #expect(query == AgentSearchQuery())
    }

    @Test func rankConflictKeepsTheRepairsAndGrowsWithTextSize() throws {
        let surface = CodexSearchSurface(engine: CodexSearchEngine(catalog: .bundled), remoteArt: false)
        let query = CodexSearchQuery(category: .wEngines, text: "qing", tokens: [.specialty(.rupture), .rank(.b)])
        let card = try #require(surface.suggestions(for: query).recovery)
        let copy = card.copy(for: query)
        #expect(copy.title == "No B-rank match for “qing”")
        #expect(copy.detail == "Change the rank or remove the name.")
        #expect(card.fixes.count == 2)

        func size(_ type: DynamicTypeSize, width: CGFloat, height: CGFloat? = nil) -> CGSize {
            let panel = SearchRecoveryCard(card, query: .constant(query)).dynamicTypeSize(type)
            let renderer = ImageRenderer(content: panel)
            renderer.proposedSize = ProposedViewSize(width: width, height: height)
            var result = CGSize.zero
            renderer.render { size, _ in result = size }
            return result
        }
        let standard = size(.large, width: 370)
        #expect(standard.width == 370)
        #expect(standard.height > 94 + 2 * 68 + 44)
        let larger = size(.accessibility3, width: 370, height: 120)
        #expect(larger.width == standard.width)
        #expect(larger.height > standard.height)
        let narrow = size(.large, width: 288)
        #expect(narrow.width == 288)
        #expect(narrow.height > standard.height)
        let narrowLarge = size(.accessibility3, width: 288, height: 120)
        #expect(narrowLarge.width == narrow.width)
        #expect(narrowLarge.height >= narrow.height)
        #expect(size(.large, width: 288, height: narrow.height + 120).height == narrow.height + 120)
    }

    @Test func equipmentRecoveryRespectsTheReadGateAndSource() {
        var inputs = PublicInputs(now: america(12, 4, 9, 41), account: .hoyolab(fixtureRole, fixtureAccount))
        #expect(!inputs.canRetryEquipment)
        inputs.agentReads.buildsError = .offline
        inputs.gate = .retryLater(.offline, at: inputs.now.addingTimeInterval(60))
        #expect(inputs.canRetryEquipment)
        inputs.agentReads.isReading = true
        #expect(!inputs.canRetryEquipment)
        inputs.agentReads.isReading = false
        inputs.gate = .paused(.captchaRequired(retcode: 1034), since: inputs.now)
        #expect(!inputs.canRetryEquipment)
        inputs.account = .uidOnly(fixtureRole)
        inputs.agentReads.buildsError = nil
        inputs.agentReads.showcaseError = .offline
        #expect(inputs.canRetryEquipment)
        inputs.agentReads.showcaseError = .invalidUID
        #expect(!inputs.canRetryEquipment)
        inputs.account = .none
        #expect(!inputs.canRetryEquipment)
    }
}
