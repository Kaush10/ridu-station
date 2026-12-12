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
    /// Where this page was left earlier in the session. Its screen lands it at the same offset, so the saved band waits.
    let session: DeckPlace?
    @State private var pending: String?
    private let store = CodexListPreferences()

    init(scope: CodexListScope, sections: [DeckSection], marks: UnobservedScrollMarks,
         position: Binding<ScrollPosition>, session: DeckPlace? = nil) {
        self.scope = scope
        self.sections = sections
        self.marks = marks
        _position = position
        self.session = session
        // Pending from the first frame: the page reports idle at the top before it lays out, and that must not save.
        _pending = State(initialValue: Self.saved(scope, session: session, in: store))
    }

    /// The band a page lands on when it opens, unless the session already knows where it was left.
    static func saved(_ scope: CodexListScope, session: DeckPlace?, in store: CodexListPreferences) -> String? {
        guard CodexListPreferences.restoresLists, session == nil else { return nil }
        return store[restore: scope].anchor
    }

    func body(content: Content) -> some View {
        let bands = sections.flatMap { DeckBandCards.bands(in: $0).map(\.id) }
        let target = pending.flatMap { bands.contains($0) ? $0 : nil }
        content
            .onChange(of: scope) { _, scope in
                pending = Self.saved(scope, session: session, in: store)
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
            // A later response can fill the page around the band (a cycle loads above the catalog), so land it again
            // whenever the bands change, until a finger takes the page.
            .task(id: Landing(target: target, bands: bands)) {
                guard let target else { return }
                await Task.yield()
                guard !Task.isCancelled, pending == target else { return }
                position.scrollTo(id: target, anchor: .top)
            }
    }
}

private struct Landing: Hashable {
    let target: String?
    let bands: [String]
}
