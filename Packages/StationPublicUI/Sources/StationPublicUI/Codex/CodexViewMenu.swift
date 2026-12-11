import StationCore
import SwiftUI

/// The Codex view menu's sort, group and filter sections for one category (menus.md §3). Every pick lands through
/// `animation`, so the deck re-flows in one move (M4).
struct CodexViewMenu: View {
    let category: CodexCategory
    let preferences: CodexPreferences
    @Binding var tokens: [CodexSearchToken]
    let animation: Animation?

    var body: some View {
        let sort = preferences.sort(category).animation(animation)
        let tokens = $tokens.animation(animation)
        switch category {
        case .bosses:
            DeckChoiceSection(title: "Sort by", options: [("cycle", "Cycle order"), ("name", "Name"), ("hp", "Most HP")],
                              selection: sort)
            group([("cycle", "This cycle first"), ("tier", "Tier")])
            Section {
                DeckTokenMenu(title: "Weakness", options: AgentsStyle.attributes.map(CodexSearchToken.weakness),
                              tokens: tokens, name: { Self.attribute($0) })
                DeckTokenMenu(title: "Resists", options: AgentsStyle.attributes.map(CodexSearchToken.resists),
                              tokens: tokens, name: { Self.attribute($0) })
            }
            DeckClearFilters(tokens: tokens)
        case .wEngines:
            DeckChoiceSection(title: "Sort by", options: [("rank", "Rank"), ("baseATK", "Base ATK"), ("name", "Name")],
                              selection: sort)
            group([("owned", "On your agents"), ("specialty", "Specialty"), ("none", "None")])
            Section {
                DeckTokenMenu(title: "Rank", options: [.rank(.s), .rank(.a), .rank(.b)], tokens: tokens)
                DeckTokenMenu(title: "Specialty", options: CodexStyle.filterSpecialties.map(CodexSearchToken.specialty),
                              tokens: tokens)
            }
            Section {
                Toggle("Equipped only", isOn: preferences.equippedOnly.animation(animation))
            }
            DeckClearFilters(tokens: tokens)
        case .driveDiscs:
            DeckChoiceSection(title: "Sort by", options: [("usage", "Usage"), ("name", "Name")], selection: sort)
            group([("domain", "Domain"), ("none", "None")])
            DeckClearFilters(tokens: tokens)
        case .bangboos:
            // 01b.2c also names a Faction filter; the bundle carries no Bangboo factions (05.8), so it waits for data.
            DeckChoiceSection(title: "Sort by", options: [("level", "Level"), ("rank", "Rank"), ("name", "Name")],
                              selection: sort)
            Section {
                DeckTokenMenu(title: "Attribute", options: AgentsStyle.attributes.map(CodexSearchToken.attribute),
                              tokens: tokens)
            }
            DeckClearFilters(tokens: tokens)
        case .agents:
            // No board draws this menu; menus.md §5 #4 mirrors the Bangboos menu plus the agent filters.
            DeckChoiceSection(title: "Sort by", options: [("level", "Level"), ("rank", "Rank"), ("name", "Name")],
                              selection: sort)
            Section {
                DeckTokenMenu(title: "Attribute", options: AgentsStyle.attributes.map(CodexSearchToken.attribute),
                              tokens: tokens)
                DeckTokenMenu(title: "Specialty", options: CodexStyle.filterSpecialties.map(CodexSearchToken.specialty),
                              tokens: tokens)
                DeckTokenMenu(title: "Rank", options: [.rank(.s), .rank(.a)], tokens: tokens)
            }
            DeckClearFilters(tokens: tokens)
        }
    }

    @ViewBuilder
    private func group(_ options: [(String, String)]) -> some View {
        if let group = preferences.group(category) {
            DeckChoiceSection(title: "Group by", options: options, selection: group.animation(animation))
        }
    }

    /// Inside a Weakness or Resists submenu the attribute alone names the pick.
    private static func attribute(_ token: CodexSearchToken) -> String {
        switch token {
        case .weakness(let attribute), .resists(let attribute), .attribute(let attribute): attribute.rawValue
        default: token.label
        }
    }
}
