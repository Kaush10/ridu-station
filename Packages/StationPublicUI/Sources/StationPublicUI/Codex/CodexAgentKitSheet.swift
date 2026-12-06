import StationCore
import StationDesignKit
import SwiftUI

struct CodexAgentKitSheet: View {
    let name: String
    @Environment(PublicStation.self) private var station

    var body: some View {
        let agent = station.inputs.catalog.agent(named: name)
        let subtitle = agent.map { [$0.attribute.rawValue, $0.specialty.rawValue, $0.faction].compactMap { $0 } }
        StationDrawer(.workspace) {
            StationDrawerHeader(agent?.fullName ?? name, subtitle: subtitle?.joined(separator: " · "))
            AgentKitDetails(name: name)
        }
    }
}

struct AgentKitDetails: View {
    let name: String
    @Environment(PublicStation.self) private var station

    var body: some View {
        CompanionDetailView(subject: "agent kit", load: { await station.loadAgentKit(named: name) }) { board in
            CodexSkillSection(title: "Skills", rows: board.skills)
            CodexSkillSection(title: "Mindscape Cinema", rows: board.mindscapes)
        }
        .id(name)
    }
}
