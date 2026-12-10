#if DEBUG
import StationCore
import StationDesignKit
import SwiftUI

/// The On Deck parts on fixture data: both slabs with their tucked tabs, the collapsed strip, M8 on demand.
struct OnDeckLab: View {
    enum Page: String, CaseIterable, Identifiable {
        case agent, bangboo, strip
        var id: Self { self }

        var title: String {
            switch self {
            case .agent: "Agent"
            case .bangboo: "Bangboo"
            case .strip: "Strip"
            }
        }
    }

    @State private var page: Page
    @State private var lit = true
    @State private var slow = false
    @State private var collapse: CGFloat = 1
    @State private var replays = 0
    @State private var taps = 0
    @Environment(PublicStation.self) private var station

    init(page: Page) {
        _page = State(initialValue: page)
    }

    var body: some View {
        let inputs = station.inputs
        let board = station.agentsBoard
        let sections = board.sections(AgentsQuery())
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Picker("Part", selection: $page) {
                    ForEach(Page.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 210)
                Spacer(minLength: 0)
                Toggle("0.25×", isOn: $slow).toggleStyle(.button).buttonStyle(.plain)
                    .publicText(DeckLabStyle.toggle(slow))
            }
            HStack(spacing: 12) {
                Button("Replay M8") { replay() }
                    .publicText(DeckLabStyle.toggle(true))
                    .accessibilityIdentifier("onDeckLab.replay")
                Text("taps \(taps)").publicText(DeckLabStyle.slot)
                Spacer(minLength: 0)
                Text("collapse \(String(format: "%.2f", collapse))").publicText(DeckLabStyle.slot)
            }
            Slider(value: $collapse, in: 0...1)
                .accessibilityIdentifier("onDeckLab.collapse")

            switch page {
            case .agent:
                if let deck = AgentsOnDeck(agentsIn: board, sections: sections, inputs: inputs) {
                    AgentsOnDeckAnchor(deck: deck, tab: AgentsDeckTab(bangboosIn: board, inputs: inputs), lit: lit,
                                       pace: pace, onOpen: { taps += 1 }, onSwap: { page = .bangboo })
                }
            case .bangboo:
                if let deck = AgentsOnDeck(bangboosIn: board, agentSections: sections, inputs: inputs) {
                    AgentsOnDeckAnchor(deck: deck, tab: AgentsDeckTab(agentsIn: board, sections: sections), lit: lit,
                                       pace: pace, onOpen: { taps += 1 }, onSwap: { page = .agent })
                }
            case .strip:
                VStack(spacing: 16) {
                    if let deck = AgentsOnDeck(agentsIn: board, sections: sections, inputs: inputs) {
                        AgentsOnDeckStrip(deck: deck, progress: collapse) { taps += 1 }
                    }
                    if let deck = AgentsOnDeck(bangboosIn: board, agentSections: sections, inputs: inputs) {
                        AgentsOnDeckStrip(deck: deck, progress: collapse) { taps += 1 }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PublicColor.ground)
        .accessibilityAddTraits(.isModal)
        .task { await station.readAgents() }
        .task(id: replays) {
            guard replays > 0 else { return }
            try? await Task.sleep(for: .seconds(0.6))
            lit = true
        }
    }

    private var pace: Double { slow ? 0.25 : 1 }

    /// Dark for a beat, then the power-on.
    private func replay() {
        lit = false
        replays += 1
    }
}

public extension View {
    /// Covers the app with the On Deck lab when its defaults set `onDeckLab` to a page: agent, bangboo or strip.
    func onDeckLabLaunch() -> some View {
        overlay {
            if let name = UserDefaults.standard.string(forKey: "onDeckLab") {
                OnDeckLab(page: OnDeckLab.Page(rawValue: name) ?? .agent)
            }
        }
    }
}
#endif
