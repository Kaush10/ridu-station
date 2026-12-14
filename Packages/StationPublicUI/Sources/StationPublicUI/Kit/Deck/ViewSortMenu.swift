import StationCore
import StationDesignKit
import SwiftUI

extension View {
    func stationToolbarGlass() -> some View {
        labelStyle(.iconOnly)
            .frame(width: PublicMetric.tap, height: PublicMetric.tap)
            .stationInteractiveGlass(in: Circle())
    }
}

struct ViewSortMenu<Content: View>: View {
    @Binding var layout: CodexListLayout
    @ViewBuilder let content: Content

    var body: some View {
        Menu {
            ControlGroup {
                Toggle(isOn: pick(.gallery)) { Label("Gallery", systemImage: Self.glyph(.gallery)) }
                Toggle(isOn: pick(.ledger)) { Label("Ledger", systemImage: Self.glyph(.ledger)) }
            }
            content
        } label: {
            Image(systemName: Self.glyph(layout))
                .publicText(ViewSortMenuStyle.glyph)
                .contentTransition(.symbolEffect(.replace))
                .animation(PublicMotion.deckMorph, value: layout)
                .frame(width: SearchFieldStyle.height, height: SearchFieldStyle.height)
                .contentShape(.circle)
                .glassEffect(SearchFieldStyle.glass.interactive(), in: .circle)
        }
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .accessibilityLabel("View and sort")
        .accessibilityValue(layout == .gallery ? "Gallery" : "Ledger")
    }

    static func glyph(_ layout: CodexListLayout) -> String {
        layout == .gallery ? "square.grid.2x2" : "list.bullet.rectangle"
    }

    private func pick(_ target: CodexListLayout) -> Binding<Bool> {
        Binding { layout == target } set: { if $0 { layout = target } }
    }
}

private enum ViewSortMenuStyle {
    static let glyph = PublicTextStyle(20, .semibold, maxScale: 1.2)
}

struct DeckChoiceSection<Value: Hashable>: View {
    let title: String
    let options: [(Value, String)]
    @Binding var selection: Value

    var body: some View {
        // Checkmarked toggles, not an inline Picker: an inline Picker swallows the section title in a menu.
        Section(title) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                Toggle(option.1, isOn: Binding { selection == option.0 } set: { if $0 { selection = option.0 } })
            }
        }
    }
}

struct DeckTokenMenu<Token: SearchToken>: View {
    let title: String
    let options: [Token]
    @Binding var tokens: [Token]
    var name: (Token) -> String = \.label

    var body: some View {
        let chosen = tokens.first { options.contains($0) }
        Menu {
            Picker(title, selection: Binding { chosen } set: { next in
                tokens.removeAll { options.contains($0) }
                if let next { tokens.append(next) }
            }) {
                Text("Any").tag(Token?.none)
                ForEach(options) { Text(name($0)).tag(Optional($0)) }
            }
            .pickerStyle(.inline)
        } label: {
            Text(title)
            Text(chosen.map(name) ?? "Any")
        }
    }
}

struct DeckClearFilters<Token: SearchToken>: View {
    @Binding var tokens: [Token]

    var body: some View {
        Button("Clear filters") { tokens.removeAll() }.disabled(tokens.isEmpty)
    }
}

extension View {
    func deckReflow<Value: Equatable>(on value: Value, reduceMotion: Bool) -> some View {
        deckReflow(on: value, settled: true, reduceMotion: reduceMotion)
    }

    /// A change of `settled` lands still and silent, whatever `value` does with it: the roster's first read brings its
    /// starred agents, and that is an arrival, not a re-flow.
    func deckReflow<Value: Equatable, Settled: Equatable>(on value: Value, settled: Settled,
                                                         reduceMotion: Bool) -> some View {
        animation(nil, value: settled)
            .animation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion), value: value)
            .sensoryFeedback(PublicHaptics.selection, trigger: DeckReflowKey(value: value, settled: settled)) { old, new in
                old.settled == new.settled
            }
    }
}

private struct DeckReflowKey<Value: Equatable, Settled: Equatable>: Equatable {
    let value: Value
    let settled: Settled
}
