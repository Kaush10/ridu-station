import StationCore
import SwiftUI

struct AgentsViewMenu: View {
    let list: AgentsList
    var owned = true
    @Binding var sort: String
    @Binding var tokens: [AgentSearchToken]
    @Binding var starredFirst: Bool

    var body: some View {
        switch list {
        case .agents:
            DeckChoiceSection(title: "Sort by", options: [("level", "Level"), ("grade", "Build grade"),
                                                          ("changed", "Recently changed")], selection: $sort)
            Section {
                DeckTokenMenu(title: "Attribute", options: AgentsStyle.attributes.map(AgentSearchToken.attribute),
                              tokens: $tokens)
                DeckTokenMenu(title: "Specialty", options: CodexStyle.filterSpecialties.map(AgentSearchToken.specialty),
                              tokens: $tokens)
                DeckTokenMenu(title: "Rank", options: [.rank(.s), .rank(.a)], tokens: $tokens)
            }
            if owned {
                Toggle("Starred first", isOn: $starredFirst)
                Toggle("Built only", isOn: Binding { tokens.contains(.built) } set: { on in
                    tokens.removeAll { $0 == .built }
                    if on { tokens.append(.built) }
                })
            }
            DeckClearFilters(tokens: $tokens)
        case .bangboos:
            DeckChoiceSection(title: "Sort by", options: [("level", "Level"), ("name", "Name")], selection: $sort)
            Section {
                DeckTokenMenu(title: "Attribute", options: AgentsStyle.attributes.map(AgentSearchToken.attribute),
                              tokens: $tokens)
            }
            DeckClearFilters(tokens: $tokens)
        }
    }
}
