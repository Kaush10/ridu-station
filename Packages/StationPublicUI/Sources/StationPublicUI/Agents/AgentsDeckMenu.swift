import StationCore
import StationDesignKit
import SwiftUI

struct AgentsDeckMenu: View {
    let list: AgentsList
    let board: AgentsBoard
    @Binding var choice: AgentsDeckChoice
    let collapse: () -> Void

    var body: some View {
        Menu {
            Picker("On deck", selection: $choice) {
                Label("Best rated", systemImage: "trophy").tag(AgentsDeckChoice.bestRated)
                if list == .agents {
                    Label("Recent upgrade", systemImage: "chart.line.uptrend.xyaxis").tag(AgentsDeckChoice.recentUpgrade)
                }
            }
            .pickerStyle(.inline)

            Menu {
                Picker("Selection", selection: $choice) {
                    if list == .agents {
                        ForEach(board.agents.sorted { $0.name < $1.name }) { agent in
                            Text(agent.name).tag(AgentsDeckChoice.specific(agent.id.rawValue))
                        }
                    } else {
                        ForEach(board.bangboos.sorted { $0.name < $1.name }) { bangboo in
                            Text(bangboo.name).tag(AgentsDeckChoice.specific(bangboo.id))
                        }
                    }
                }
                .pickerStyle(.inline)
            } label: {
                Label(list == .agents ? "Select agent" : "Select Bangboo", systemImage: "person.crop.circle")
            }
            Divider()
            Button("Collapse", systemImage: "rectangle.compress.vertical", action: collapse)
        } label: {
            Image(systemName: "ellipsis")
                .fixedPublicFont(.symbol(15, .semibold))
                .foregroundStyle(PublicColor.white)
                .frame(width: PublicMetric.tap, height: PublicMetric.tap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .stationInteractiveGlass(in: Circle().inset(by: (PublicMetric.tap - 34) / 2))
        .accessibilityLabel(list == .agents ? "Choose featured agent" : "Choose featured Bangboo")
        .accessibilityIdentifier("agents.onDeck.menu")
    }
}
