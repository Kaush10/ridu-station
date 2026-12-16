import Foundation
import StationCore

/// The Agents list as it stood when a build was opened from it. Build detail pages through this order, so a sync or a
/// new star can't reshuffle it under the open sheet.
struct AgentsBrowse: Hashable {
    let route: PublicSheetRoute
    let uid: GameUID?
    let agents: [AgentID]
    private let opened: AgentID
    /// On Deck opens a build without leaving its slab, so paging from there never moves the list.
    private let fromOnDeck: Bool

    init(opening agent: AgentID, from board: AgentsBoard, query: AgentsQuery, uid: GameUID?,
         fromOnDeck: Bool = false) {
        self.init(opening: agent, order: AgentsOnDeck.flattened(board.sections(query)).map(\.id),
                  uid: uid, fromOnDeck: fromOnDeck)
    }

    init(opening agent: AgentID, order: [AgentID], uid: GameUID?, fromOnDeck: Bool = false) {
        route = .build(agent, .overview)
        self.uid = uid
        opened = agent
        self.fromOnDeck = fromOnDeck
        agents = order
    }

    /// Empty once another profile is selected: its roster never had this order.
    func order(on uid: GameUID?) -> [AgentID] { uid == self.uid ? agents : [] }

    /// Nil when `agent` wasn't in the list, such as a W-Engine's other wearer: paging then stays on the full roster.
    func following(_ agent: AgentID) -> AgentsBrowse? { agents.contains(agent) ? self : nil }

    /// The band to scroll to once the sheet closes on `shown`. Nil keeps the list where it is: nobody paged away, the
    /// profile changed, the list no longer holds that agent, or its band is already in full view.
    func band(returningTo shown: AgentID?, on uid: GameUID?, in deck: AgentsDeck, ledger: Bool,
              marks: UnobservedScrollMarks) -> String? {
        guard let shown, shown != opened, !fromOnDeck, uid == self.uid else { return nil }
        let targets: [AgentsDeckTarget?] = [.agent(shown), .kit(shown)]
        for section in deck.sections {
            for band in DeckBandCards.bands(in: section)
            where band.cards.contains(where: { targets.contains(deck.targets[$0.id]) }) {
                // The pinned header covers the top of the page. A point absorbs layout rounding.
                if let frame = marks.bands[band.id], frame.minY >= section.headerHeight(ledger: ledger) - 1,
                   frame.maxY <= marks.viewport + 1 { return nil }
                return band.id
            }
        }
        return nil
    }
}

/// The agent an open build was last paged to. Unobserved, so a page under the sheet never redraws the list.
final class AgentsPagedMark {
    var agent: AgentID?
}
