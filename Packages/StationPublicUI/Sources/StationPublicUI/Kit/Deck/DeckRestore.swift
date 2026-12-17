import StationCore
import SwiftUI

extension CodexListPreferences {
    static var restoresLists: Bool {
        #if DEBUG
        if StationStateFixture.current != nil { return false }
        #endif
        return true
    }

    func agentSearch(_ scope: CodexListScope) -> AgentSearchQuery {
        let value = self[restore: scope]
        guard case let .agents(tokens) = value.filters else { return AgentSearchQuery(text: value.text) }
        return AgentSearchQuery(text: value.text, tokens: tokens)
    }

    func codexSearch(_ category: CodexCategory) -> CodexSearchQuery {
        let value = self[restore: .codex(category.listScope)]
        var query = CodexSearchQuery(category: category.searchCategory, text: value.text)
        if case let .codex(tokens) = value.filters { query.setTokens(tokens) }
        return query
    }
}

/// Save the settled band only. A new response can change the bands, so wait for the saved ID to exist.
struct DeckRestore: ViewModifier {
    let scope: CodexListScope
    let sections: [DeckSection]
    let marks: UnobservedScrollMarks
    @Binding var position: ScrollPosition
    var skipRestore = false
    @State private var pending: String?
    private let store = CodexListPreferences()

    func body(content: Content) -> some View {
        let target = pending.flatMap { id in
            sections.contains { DeckBandCards.bands(in: $0).contains { $0.id == id } } ? id : nil
        }
        content
            .onChange(of: scope, initial: true) { _, _ in
                guard CodexListPreferences.restoresLists else { return }
                pending = skipRestore ? nil : store[restore: scope].anchor
            }
            .onScrollGeometryChange(for: CGFloat.self) { $0.containerSize.height } action: { _, height in
                marks.viewport = height
            }
            .onScrollPhaseChange { _, phase, context in
                guard CodexListPreferences.restoresLists else { return }
                if phase == .interacting { pending = nil }
                guard phase == .idle, pending == nil else { return }
                let top = context.geometry.contentOffset.y + context.geometry.contentInsets.top
                store[restore: scope].anchor = top > 1 ? marks.place(in: sections)?.id : nil
            }
            .task(id: target) {
                guard let target else { return }
                await Task.yield()
                guard !Task.isCancelled, pending == target else { return }
                position.scrollTo(id: target, anchor: .top)
                pending = nil
            }
    }
}
