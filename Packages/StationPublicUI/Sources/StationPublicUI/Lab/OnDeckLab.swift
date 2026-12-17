#if DEBUG
import StationCore
import StationDesignKit
import SwiftUI

struct OnDeckLab: View {
    enum Page: String, CaseIterable, Identifiable {
        case agent, bangboo
        var id: Self { self }

        var title: String {
            switch self {
            case .agent: "Agent"
            case .bangboo: "Bangboo"
            }
        }
    }

    @State private var page: Page
    @State private var lit = true
    @State private var slow = false
    @State private var replays = 0
    @State private var tabFeedback = DeckTabFeedback()
    @State private var taps = 0
    @Environment(PublicStation.self) private var station

    init(page: Page) {
        _page = State(initialValue: page)
    }

    var body: some View {
        let inputs = station.inputs
        let board = station.agentsBoard
        let faces = AgentsDeckFaces(board, inputs: inputs)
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
            }
            AgentsOnDeckAnchor(faces: faces, list: page == .agent ? .agents : .bangboos, lit: lit,
                               pace: pace, onOpen: { taps += 1 }, onSwap: { page = page == .agent ? .bangboo : .agent })
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PublicColor.ground)
        .modifier(DeckTabHaptics(feedback: tabFeedback))
        .accessibilityAddTraits(.isModal)
        .task { await station.readAgents() }
        .task(id: replays) {
            guard replays > 0 else { return }
            try? await Task.sleep(for: .seconds(0.6))
            lit = true
        }
    }

    private var pace: Double { slow ? 0.25 : 1 }

    private func replay() {
        lit = false
        replays += 1
    }
}

public extension View {
    /// Covers the app with the On Deck lab when its defaults set `onDeckLab` to a page: agent or bangboo.
    func onDeckLabLaunch() -> some View {
        overlay {
            if let name = UserDefaults.standard.string(forKey: "onDeckLab") {
                OnDeckLab(page: OnDeckLab.Page(rawValue: name) ?? .agent)
            }
        }
    }
}
#endif
