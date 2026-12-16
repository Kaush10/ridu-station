import StationCore

/// The Agents list as it stood when a build was opened from it. Build detail pages through this order, so a sync or a
/// new star can't reshuffle it under the open sheet.
struct AgentsBrowse: Hashable {
    let route: PublicSheetRoute
    let uid: GameUID?
    let agents: [AgentID]

    init(opening agent: AgentID, from board: AgentsBoard, query: AgentsQuery, uid: GameUID?) {
        route = .build(agent, .overview)
        self.uid = uid
        agents = AgentsOnDeck.flattened(board.sections(query)).map(\.id)
    }

    /// Empty once another profile is selected: its roster never had this order.
    func order(on uid: GameUID?) -> [AgentID] { uid == self.uid ? agents : [] }

    /// Nil when `agent` wasn't in the list, such as a W-Engine's other wearer: paging then stays on the full roster.
    func following(_ agent: AgentID) -> AgentsBrowse? { agents.contains(agent) ? self : nil }
}
