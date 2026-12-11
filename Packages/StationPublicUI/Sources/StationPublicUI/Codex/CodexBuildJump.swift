import StationCore

extension PublicNavigation {
    /// The one way a Codex drawer opens an agent's build: its "Build ›" and "Equipped by" rows all call this.
    func openBuild(_ agent: AgentID, from root: PublicRoot) {
        present(PublicSheetRoute.build(agent, .overview), on: root)
    }
}
