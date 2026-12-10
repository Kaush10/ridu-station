import StationCore
import SwiftUI

/// The sort and filter half of the Agents view menu (02.3). The layout pair above it belongs to `ViewSortMenu`. A
/// filter pick adds a token to the field, so the menu and the field share one set of filters.
struct AgentsViewMenu: View {
    let list: AgentsList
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
            Section {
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
