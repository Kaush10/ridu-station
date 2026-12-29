#if RIDU_PAID_PASS && os(iOS)
import StationCore
import StationDesignKit
import SwiftUI

#if !RIDU_LOCAL_ICONS
struct CollectionFitting: View {
    let collection: StationCollection
    let store: StationIconStore
    @Environment(PublicStation.self) private var station
    @State private var picked = 0
    @Binding var agentID: AgentID?
    @Binding var skin: StoreCard.Skin
    let build: BuildBoard?
    @State private var preview: StationPreset?
    @State private var previewImage: CGImage?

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
                    WidgetPreview(preset: preset, image: previewImage)
                    FrameGrid(preset: Binding(get: { preset }, set: { preview = $0 }), image: previewImage,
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
            if collection == .frames, let uid = station.inputs.uid {
                let presets = await WidgetLibrary().loadPresets()
                guard !Task.isCancelled else { return }
                preview = presets.first { $0.uid == uid } ?? StationPreset(uid: uid, name: "Daily")
            }
        }
        .task(id: collection == .frames ? preview?.id : nil) {
            guard collection == .frames, let preset = preview else { return }
            let image = await WidgetLibrary().loadImage(for: preset, maxPixelSize: WidgetLibrary.storageMaxPixelSize)
            guard !Task.isCancelled else { return }
            previewImage = image
        }
        .onChange(of: collection, initial: true) {
            picked = 0
            if collection != .frames { previewImage = nil }
        }
    }

    @ViewBuilder private var share: some View {
        let agents = station.agentsBoard.agents
        if let board = build {
            StoreCard(board: board, skin: skin).frame(height: 210)
            HStack {
                Text("SHARE CARD SKINS").publicText(PublicType.kicker)
                Spacer()
                Menu {
                    ForEach(agents) { agent in Button(agent.name) { agentID = agent.id } }
                } label: { CraftChoice(board.agent.name) }.menuIndicator(.hidden).buttonStyle(.plain)
            }
            HStack {
                ForEach(StoreCard.Skin.allCases, id: \.self) { option in
                    Button { skin = option } label: {
                        VStack {
                            StoreCard(board: board, skin: option).frame(width: 330, height: 209)
                                .scaleEffect(0.3).frame(width: 99, height: 63)
                                .padding(2).background(skin == option ? PublicColor.aluminum : Color.clear,
                                                      in: .rect(cornerRadius: 9))
                            Text(option.rawValue).dial(14)
                            Text(option == .standard ? "Free" : store.shareSkinsUnlocked ? "Owned" : "In pack")
                                .dial(12, .medium, option == .standard ? PublicColor.lcdInk : PublicColor.detail)
                        }.frame(maxWidth: .infinity)
                    }
                }
            }.padding(10).publicSurface(.well(radius: PublicRadius.slab))
        } else { SettingsFooter("Open an agent build to preview a card.") }
        SettingsFooter("Keep your build, artwork and stats free. This pack unlocks the card finishes.")
    }
}

#endif

struct StoreCard: View {
    enum Skin: String, CaseIterable { case standard = "Standard", silver = "Silver", crt = "CRT" }
    let board: BuildBoard
    let skin: Skin
    var portrait: CGImage?

    static func build(_ station: PublicStation, agentID: AgentID?) -> BuildBoard? {
        let agents = station.agentsBoard.agents
        let agent = agents.first { $0.id == agentID } ?? agents.first { $0.build?.value != nil } ?? agents.first
        return agent.flatMap { BuildBoard(station.inputs, roster: station.agentsBoard, agent: $0.id) }
    }

    func export(using store: StationIconStore) -> RenderedSharePNG {
        RenderedSharePNG { await render(using: store) }
    }

    private func render(using store: StationIconStore) async -> CGImage? {
        var card = self
        if let url = board.agent.art {
            card.portrait = await PublicImageCache.shared.image(for: url, maxPixelSize: 900)
        }
        guard !Task.isCancelled, skin == .standard || store.shareSkinsUnlocked else { return nil }
        return RenderedSharePNG.renderCard(card.frame(width: 364, height: 210), padding: 0, scale: 3)
    }

    var body: some View {
        HStack(spacing: 12) {
            AgentsPortrait(name: board.agent.name, art: board.agent.art, attribute: board.agent.attribute,
                           radius: 12, depth: .hero, focus: .center, monogram: 48,
                           image: portrait.map { Image(decorative: $0, scale: 3) }).frame(width: 126)
            VStack(alignment: .leading, spacing: 7) {
                if let faction = board.faction {
                    Text(faction.uppercased()).dial(10, .bold, PublicColor.lcdInk).tracking(1)
                }
                Text(board.agent.fullName).dial(21, .bold)
                let role = [board.attributeName, board.agent.specialty?.rawValue].compactMap { $0 }.joined(separator: " / ")
                Text("Lv. \(board.agent.level)" + (role.isEmpty ? "" : " · " + role)).dial(14)
                Divider()
                ForEach(board.stats.filter { [.atk, .critRate, .critDMG].contains($0.id) }) { stat in
                    HStack {
                        Text(BuildFormat.statName(stat.id))
                        Spacer()
                        Text(BuildFormat.amount(stat.amount))
                    }.dial(13)
                }
            }
        }.padding(12).background(skin == .crt ? PublicColor.onAirGlow.opacity(0.2) : PublicColor.sidebarChamber)
            .clipShape(.rect(cornerRadius: PublicRadius.tile))
            .padding(skin == .standard ? 0 : 5).background(skin == .silver ? PublicColor.aluminum : PublicColor.lcdGlass,
                                                     in: .rect(cornerRadius: PublicRadius.slab))
    }
}
#endif
