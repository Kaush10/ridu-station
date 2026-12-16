import Foundation
import StationCore

/// The list as it stood when a Build or Bangboo was opened. The drawer pages through this order, so a sync or a
/// new star can't reshuffle it under the open sheet.
struct AgentsBrowse: Hashable {
    let route: PublicSheetRoute
    let uid: GameUID?
    let agents: [AgentID]
    let bangboos: [Int]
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
        bangboos = []
        self.fromOnDeck = fromOnDeck
        agents = order
    }

    init(bangboo id: Int, from deck: AgentsDeck, uid: GameUID?) {
        route = .bangboo(id)
        self.uid = uid
        agents = []
        fromOnDeck = false
        bangboos = deck.sections.flatMap(\.cards).compactMap { card in
            guard case .bangboo(let id) = deck.targets[card.id] else { return nil }
            return id
        }
    }

    /// Empty once another profile is selected: its roster never had this order.
    func order(on uid: GameUID?) -> [AgentID] { uid == self.uid ? agents : [] }

    /// Nil when `agent` wasn't in the list, such as a W-Engine's other wearer: paging then stays on the full roster.
    func following(_ agent: AgentID) -> AgentsBrowse? { agents.contains(agent) ? self : nil }

    func band(returningTo shown: AgentsDeckTarget?, on uid: GameUID?, in deck: AgentsDeck, ledger: Bool,
              marks: UnobservedScrollMarks) -> String? {
        guard let shown, !fromOnDeck, uid == self.uid else { return nil }
        switch (route, shown) {
        case let (.build(opened, _), .agent(id)) where opened != id:
            return marks.bandToReveal(in: deck.sections, ledger: ledger) {
                let target = deck.targets[$0.id]
                return target == .agent(id) || target == .kit(id)
            }
        case let (.bangboo(opened), .bangboo(id)) where opened != id:
            return marks.bandToReveal(in: deck.sections, ledger: ledger) { deck.targets[$0.id] == shown }
        default:
            return nil
        }
    }
}
