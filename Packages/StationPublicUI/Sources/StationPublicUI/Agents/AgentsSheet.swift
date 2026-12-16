import StationCore
import SwiftUI

struct AgentsSheet: View {
    let route: PublicSheetRoute
    let root: PublicRoot
    var browse: AgentsBrowse? = nil
    var onPage: (AgentsDeckTarget) -> Void = { _ in }

    var body: some View {
        switch route {
        case .build(let agent, let tab):
            BuildSheet(agent: agent, browse: browse, root: root, tab: tab) { onPage(.agent($0)) }
        case .buildHistory(let agent): BuildHistorySheet(agent: agent)
        case .compare(let agents): CompareSheet(agents: agents, root: root)
        case .bangboo(let id): BangbooSheet(bangboo: id, browse: browse) { onPage(.bangboo($0)) }
        case .discDomains: DomainsSheet()
        case .shareBuild(let agent): ShareSheet(agent: agent)
        default: EmptyView()
        }
    }
}
