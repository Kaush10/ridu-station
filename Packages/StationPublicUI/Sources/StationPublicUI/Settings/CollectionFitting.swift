#if os(iOS)
import StationCore
import StationDesignKit
import SwiftUI

struct CollectionFitting: View {
    let collection: StationCollection
    let store: StationIconStore
    @Environment(PublicStation.self) private var station
    @State private var picked = 0
    @State private var agentID: AgentID?
    @State private var preview: StationPreset?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch collection {
            case .icons:
                if let icon = StationIcon.collection.first {
                    StationIconPacks(store: store, current: icon, dark: false) { selected in
                        picked = StationIcon.collection.firstIndex(of: selected) ?? 0
                    }
                    if StationIcon.collection.indices.contains(picked) {
                        StationIconArt(icon: StationIcon.collection[picked], side: 118, dark: false)
                    }
                } else { SettingsFooter("App icons unavailable") }
            case .skins: share
            case .frames:
                if let preset = preview {
                    let image = WidgetLibrary().image(for: preset)
                    WidgetPreview(preset: preset, image: image)
                    FrameGrid(preset: Binding(get: { preset }, set: { preview = $0 }), image: image,
                              owned: store.craft.collections.contains(.frames))
                } else { SettingsFooter("Link a Proxy") }
            case .finishes:
                let finishes = WatchFinish.allCases
                let finish = finishes.indices.contains(picked) ? finishes[picked] : .stock
                let snapshot = WatchStationSnapshot.build(from: station.inputs)
                if let battery = snapshot.battery {
                    WatchGauge(glance: BatteryGlance(battery, at: station.inputs.now), finish: finish)
                        .frame(width: 184).frame(maxWidth: .infinity, minHeight: 152)
                        .publicSurface(.well(radius: PublicRadius.slab))
                }
                SettingsWell {
                    ForEach(Array(finishes.enumerated()), id: \.offset) { i, item in
                        Button { picked = i } label: {
                            HStack {
                                Text(item.rawValue).dial(16)
                                Spacer()
                                if item == finish { Image(systemName: "checkmark").foregroundStyle(PublicColor.lcdInk) }
                            }.frame(minHeight: 44).contentShape(Rectangle())
                        }
                    }
                }
                SettingsFooter("Choose a finish on Apple Watch.")
            }
        }
        .task(id: collection) {
            if collection == .skins { await station.readAgents() }
        }
        .onChange(of: collection, initial: true) {
            picked = 0
            if let uid = station.inputs.uid {
                preview = WidgetLibrary().presets.first { $0.uid == uid } ?? StationPreset(uid: uid, name: "Daily")
            }
        }
    }

    @ViewBuilder private var share: some View {
        let agents = AgentsBoard(station.inputs).agents
        let agent = agents.first { $0.id == agentID } ?? agents.first { $0.build?.value != nil } ?? agents.first
        if let agent, let board = BuildBoard(station.inputs, agent: agent.id) {
            skin(board, index: picked).frame(height: 210)
            HStack {
                Text("SHARE CARD SKINS").publicText(PublicType.kicker)
                Spacer()
                Menu {
                    ForEach(agents) { agent in Button(agent.name) { agentID = agent.id } }
                } label: { CraftChoice(agent.name) }.menuIndicator(.hidden).buttonStyle(.plain)
            }
            HStack {
                ForEach(0..<3, id: \.self) { index in
                    Button { picked = index } label: {
                        VStack {
                            skin(board, index: index).frame(width: 330, height: 209)
                                .scaleEffect(0.3).frame(width: 99, height: 63)
                                .padding(2).background(picked == index ? PublicColor.aluminum : Color.clear,
                                                      in: .rect(cornerRadius: 9))
                            Text(["Standard", "Silver", "CRT"][index]).dial(14)
                            Text(index == 0 ? "Free" : store.shareSkinsUnlocked ? "Owned" : "In pack")
                                .dial(12, .medium, index == 0 ? PublicColor.lcdInk : PublicColor.detail)
                        }.frame(maxWidth: .infinity)
                    }
                }
            }.padding(10).publicSurface(.well(radius: PublicRadius.slab))
        } else { SettingsFooter("Open an agent build to preview a card.") }
        SettingsFooter("Keep your build, artwork and stats free. This pack unlocks the card finishes.")
    }

    private func skin(_ board: BuildBoard, index: Int) -> some View {
        HStack(spacing: 12) {
            AgentsPortrait(name: board.agent.name, art: board.agent.art, attribute: board.agent.attribute,
                           radius: 12, depth: .hero, focus: .center, monogram: 48).frame(width: 126)
            VStack(alignment: .leading, spacing: 9) {
                Text(board.agent.name).dial(21, .bold)
                Text("Lv. \(board.agent.level)").dial(14)
                Divider()
                ForEach(board.stats.filter { [.atk, .critRate, .critDMG].contains($0.id) }) { stat in
                    HStack {
                        Text(BuildFormat.statName(stat.id))
                        Spacer()
                        Text(BuildFormat.amount(stat.amount))
                    }.dial(13)
                }
            }
        }.padding(12).background(index == 2 ? PublicColor.onAirGlow.opacity(0.2) : PublicColor.sidebarChamber)
            .clipShape(.rect(cornerRadius: PublicRadius.tile))
            .padding(index == 0 ? 0 : 5).background(index == 1 ? PublicColor.aluminum : PublicColor.lcdGlass,
                                                     in: .rect(cornerRadius: PublicRadius.slab))
    }
}
#endif
