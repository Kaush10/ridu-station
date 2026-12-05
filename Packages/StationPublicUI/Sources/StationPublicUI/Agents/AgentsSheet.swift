import StationCore
import SwiftUI

struct AgentsSheet: View {
    let route: PublicSheetRoute

    var body: some View {
        switch route {
        case .build(let agent, let tab): BuildSheet(agent: agent, tab: tab)
        case .buildHistory(let agent): BuildHistorySheet(agent: agent)
        case .compare(let agents): CompareSheet(agents: agents)
        case .bangboo(let id): BangbooSheet(bangboo: id)
        case .discDomains: DomainsSheet()
        case .shareBuild(let agent): ShareSheet(agent: agent)
        default: EmptyView()
        }
    }
}
