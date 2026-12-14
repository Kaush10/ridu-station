import StationCore
import Testing
@testable import StationPublicUI

struct SearchEditingTests {
    private typealias Editing = SearchEditing<AgentSearchToken>

    @Test func committingAFilterAddsItsTokenAndClearsTheText() {
        var editing = Editing(text: "fi", tokens: [.specialty(.anomaly)], selected: .specialty(.anomaly))
        editing.commit(.attribute(.fire))

        #expect(editing == Editing(text: "", tokens: [.specialty(.anomaly), .attribute(.fire)], selected: nil))
        editing.commit(.attribute(.fire))
        #expect(editing.tokens == [.specialty(.anomaly), .attribute(.fire)])
    }

    @Test func backspaceOnEmptyTextSelectsTheLastTokenThenDeletesIt() {
        var editing = Editing(text: "", tokens: [.attribute(.fire), .specialty(.anomaly)])

        let first = editing.backspace()
        #expect(first)
        #expect(editing == Editing(text: "", tokens: [.attribute(.fire), .specialty(.anomaly)], selected: .specialty(.anomaly)))
        let second = editing.backspace()
        #expect(second)
        #expect(editing == Editing(text: "", tokens: [.attribute(.fire)], selected: nil))
    }

    @Test func backspaceWithTextLeavesTheTokensToTheField() {
        var editing = Editing(text: "ja", tokens: [.attribute(.fire)])

        let spent = editing.backspace()
        #expect(!spent)
        #expect(editing == Editing(text: "ja", tokens: [.attribute(.fire)], selected: nil))

        var empty = Editing(text: "", tokens: [])
        let spentOnNothing = empty.backspace()
        #expect(!spentOnNothing)
    }

    @Test func backspaceDeletesASelectedTokenEvenWithText() {
        var editing = Editing(text: "ja", tokens: [.attribute(.fire), .specialty(.anomaly)])
        editing.select(.attribute(.fire))

        let spent = editing.backspace()
        #expect(spent)
        #expect(editing == Editing(text: "ja", tokens: [.specialty(.anomaly)], selected: nil))
    }

    @Test func backspaceIgnoresASelectionRemovedByTheFilterMenu() {
        var editing = Editing(text: "ja", tokens: [.attribute(.fire)], selected: .attribute(.fire))
        editing.tokens.removeAll()

        let spent = editing.backspace()
        #expect(!spent)
        #expect(editing == Editing(text: "ja", tokens: [], selected: nil))

        var emptyText = Editing(text: "", tokens: [.attribute(.fire), .rank(.s)], selected: .rank(.s))
        emptyText.tokens.removeLast()

        let selected = emptyText.backspace()
        #expect(selected)
        #expect(emptyText == Editing(text: "", tokens: [.attribute(.fire)], selected: .attribute(.fire)))
    }

    @Test func typingClearsTheSelection() {
        var editing = Editing(text: "", tokens: [.attribute(.fire)])
        _ = editing.backspace()
        editing.type("j")

        #expect(editing == Editing(text: "j", tokens: [.attribute(.fire)], selected: nil))
    }

    @Test func clearEmptiesTextTokensAndSelection() {
        var editing = Editing(text: "ja", tokens: [.attribute(.fire)], selected: .attribute(.fire))
        editing.clear()

        #expect(editing == Editing(text: "", tokens: [], selected: nil))
    }

    @Test func submitAndCloseKeepTheTextAndTokens() {
        var editing = Editing(text: "ja", tokens: [.attribute(.fire), .specialty(.anomaly)], selected: .attribute(.fire))
        editing.end()

        #expect(editing == Editing(text: "ja", tokens: [.attribute(.fire), .specialty(.anomaly)], selected: nil))
    }

    @Test func removingATokenDropsItAndItsSelection() {
        var editing = Editing(text: "", tokens: [.attribute(.fire), .rank(.s)], selected: .rank(.s))
        editing.remove(.rank(.s))

        #expect(editing == Editing(text: "", tokens: [.attribute(.fire)], selected: nil))
    }
}
