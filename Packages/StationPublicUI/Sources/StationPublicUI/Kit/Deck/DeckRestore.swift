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

/// Save the settled band with its offset in one record. A new response can change the bands, so wait for the saved ID
/// to exist and land it at the same offset. Rows above it can still change height (a cycle arrives, an accessibility
/// read measures rows the page only estimated), so hold the band there until a finger takes the page.
struct DeckRestore: ViewModifier {
    let scope: CodexListScope
    let sections: [DeckSection]
    let marks: UnobservedScrollMarks
    @Binding var position: ScrollPosition
    /// Where this page was left earlier in the session. Its screen lands it at the same offset, so the saved band waits.
    let session: DeckPlace?
    @State private var pending: DeckPlace?
    /// The page's content height while a band waits to land, so a change around the band lands it again.
    @State private var height: CGFloat = 0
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
    static func saved(_ scope: CodexListScope, session: DeckPlace?, in store: CodexListPreferences) -> DeckPlace? {
        guard CodexListPreferences.restoresLists, session == nil else { return nil }
        let saved = store[restore: scope]
        return saved.anchor.map { DeckPlace(id: $0, anchor: UnitPoint(x: 0.5, y: saved.anchorY ?? 0)) }
    }

    /// The band and its offset enter and leave the record together, so a new band never lands at an old offset.
    static func save(_ place: DeckPlace?, _ scope: CodexListScope, in store: CodexListPreferences) {
        store[restore: scope].setAnchor(place?.id, y: place.map { Double($0.anchor.y) })
    }

    func body(content: Content) -> some View {
        let bands = sections.flatMap { DeckBandCards.bands(in: $0).map(\.id) }
        let target = pending.flatMap { bands.contains($0.id) ? $0 : nil }
        content
            .onChange(of: scope) { _, scope in
                pending = Self.saved(scope, session: session, in: store)
            }
            .onScrollGeometryChange(for: CGFloat.self) { $0.containerSize.height } action: { _, height in
                marks.viewport = height
            }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, top in
                marks.top = top
            }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.height } action: { _, height in
                if pending != nil { self.height = height }
            }
            .onScrollPhaseChange { _, phase, context in
                if phase == .interacting { pending = nil }
                guard phase == .idle, pending == nil else { return }
                let top = context.geometry.contentOffset.y + context.geometry.contentInsets.top
                marks.settled = top > 1 ? marks.place(in: sections) : nil
                if CodexListPreferences.restoresLists { Self.save(marks.settled, scope, in: store) }
            }
            .task(id: Landing(target: target, bands: bands, height: height)) {
                guard let target else { return }
                await Task.yield()
                guard !Task.isCancelled, pending == target else { return }
                if marks.bands[target.id] == nil {
                    position.scrollTo(id: target.id, anchor: target.anchor)
                    for _ in 0..<30 {
                        guard marks.bands[target.id] == nil else { break }
                        try? await Task.sleep(for: .milliseconds(16))
                        guard !Task.isCancelled, pending == target else { return }
                    }
                }
                // Hold the drawn band by points. SwiftUI resolves an anchor between the edges again on later layouts,
                // and an accessibility read sends it to the list's end.
                guard let frame = marks.bands[target.id] else { return }
                position.scrollTo(y: frame.minY - target.anchor.y * (marks.viewport - frame.height))
                marks.settled = target
            }
    }
}

private struct Landing: Hashable {
    let target: DeckPlace?
    let bands: [String]
    let height: CGFloat
}
