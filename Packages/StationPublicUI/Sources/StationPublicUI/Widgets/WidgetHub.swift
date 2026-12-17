#if os(iOS)
import StationCore
import StationDesignKit
import SwiftUI
import WidgetKit

struct CraftHeader: View {
    let title: String
    var subtitle: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        StationDrawerHeader(title, subtitle: subtitle) {
            Button { dismiss() } label: {
                Image(systemName: "multiply").dial(17, .semibold)
                    .frame(width: 42, height: 42)
                    .publicSurface(.chrome(.graphite, shape: .rounded(21)))
            }
            .buttonStyle(PublicChromePressStyle(haptic: PublicHaptics.metalKey))
            .accessibilityLabel("Close")
        }
    }
}

struct WidgetSettings: View {
    @Environment(PublicStation.self) private var station
    @State private var hub = false
    @State private var handoff = false
    @State private var store = false
    var library = WidgetLibrary()
    @State private var count = 0
    @State private var installed = 0
    @AppStorage("station.live.battery") private var battery = true
    @AppStorage("station.live.endgame") private var endgame = true
    @AppStorage("station.live.bonus") private var bonus = true

    var body: some View {
        SettingsSection("Widgets")
        SettingsWell {
            Button { hub = true } label: {
                CraftRow(symbol: "square.grid.2x2", title: "Saved presets",
                         detail: "\(count) saved · \(installed) on your Home Screen") {
                    Text("Edit").dial(14).padding(.horizontal, 16).frame(height: 32)
                        .publicSurface(.chrome(.graphite, shape: .rounded(9)))
                }
            }
            Button { handoff = true } label: {
                CraftRow(symbol: "plus", title: "Add & assign preset", detail: "Home Screen and Lock Screen") {
                    Image(systemName: "chevron.right")
                }
            }
        }
        .buttonStyle(PublicChromePressStyle(haptic: PublicHaptics.selection))
        .sheet(isPresented: $hub, onDismiss: reload) { WidgetHub(library: library) }
        .sheet(isPresented: $handoff, onDismiss: reload) { WidgetHandoff(library: library) }
        .onAppear(perform: reload)
        SettingsSection("Live Activities")
        SettingsWell {
            live("bolt.fill", "Battery", "Show up to 4h before cap", isOn: activity(.station))
            live("cup.and.saucer", "Include 2× bonus", "Only during a bonus window", isOn: $bonus)
                .disabled(!station.inputs.notify.liveActivity || !battery)
            live("shield", "Endgame", "Final 24h of an open cycle", isOn: activity(.endgame))
        }
        .disabled(!station.liveActivitySystemAllowed)
        SettingsFooter("One activity runs at a time. Battery takes priority.")
        SettingsSection("Apple Watch")
        SettingsWell {
            let pairing = station.watchBridge.pairing
            CraftRow(symbol: "applewatch", title: pairing.isWatchAppInstalled ? "Paired, app installed" :
                        pairing.isPaired ? "Paired" : "Not paired",
                     detail: pairing.lastSyncedAt.map { "Last sent " + $0.formatted(date: .omitted, time: .shortened) }) {
                Button("Sync") { station.watchBridge.syncNow() }
                    .buttonStyle(AccountKeyStyle(kind: .metal)).disabled(!pairing.isWatchAppInstalled)
            }
            Button { store = true } label: {
                CraftRow(symbol: "square.3.layers.3d", title: "Watch finishes",
                         detail: StationIconStore.shared.craft.collections.contains(.finishes) ? "Unlocked" : "Stock OLED") {
                    Image(systemName: "chevron.right")
                }
            }.buttonStyle(PublicChromePressStyle(haptic: PublicHaptics.selection))
        }
        .sheet(isPresented: $store) { RiduStore(collection: .finishes) }
    }

    private func reload() {
        count = library.presets.filter { $0.uid == station.inputs.uid }.count
        WidgetCenter.shared.getCurrentConfigurations { result in
            let number = (try? result.get())?.count { [.systemSmall, .systemMedium, .systemLarge].contains($0.family) } ?? 0
            Task { @MainActor in installed = number }
        }
    }

    private func activity(_ kind: PublicWidgetKind) -> Binding<Bool> {
        Binding(get: { station.inputs.notify.liveActivity && (kind == .station ? battery : endgame) }, set: { on in
            if !station.inputs.notify.liveActivity { battery = false; endgame = false }
            if kind == .station { battery = on } else { endgame = on }
            var settings = station.inputs.notify
            settings.liveActivity = battery || endgame
            Task { await station.setNotify(settings) }
        })
    }

    private func live(_ symbol: String, _ title: String, _ detail: String, isOn: Binding<Bool>) -> some View {
        CraftRow(symbol: symbol, title: title, detail: detail) {
            Toggle(title, isOn: isOn).labelsHidden().tint(PublicColor.actionGreen)
        }
    }
}

struct WidgetHub: View {
    @Environment(PublicStation.self) private var station
    @State private var presets: [StationPreset] = []
    @State private var editor: StationPreset?
    @State private var handoff = false
    @State private var deleting: StationPreset?
    @State private var failed = false
    var library = WidgetLibrary()

    var body: some View {
        StationDrawer(.workspace, spacing: 14) {
            CraftHeader(title: "Widgets", subtitle: "Saved for this Proxy")
            SettingsSection("Saved presets")
            ForEach(presets) { preset in
                SettingsWell {
                    HStack(spacing: 14) {
                        WidgetPreview(preset: preset.resolved(for: StationIconStore.shared.craft),
                                      image: library.image(for: preset)).frame(width: 112)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(preset.name).publicText(PublicType.rowTitle)
                            Text("\(preset.kind.title) · All sizes").publicText(PublicType.detail)
                        }
                        Spacer(minLength: 0)
                    }.padding(.vertical, 9)
                    HStack {
                        Button { editor = preset } label: { Label("Edit", systemImage: "pencil") }
                        Spacer()
                        Button { duplicate(preset) } label: { Label("Duplicate", systemImage: "square.on.square") }
                        Spacer()
                        Button { deleting = preset } label: {
                            Label("Delete", systemImage: "trash").foregroundStyle(PublicColor.down)
                        }
                    }.dial(14).frame(minHeight: 44)
                }
            }
            if presets.isEmpty { SettingsFooter(station.inputs.uid == nil ? "Link a Proxy" : "No saved presets") }
            else { SettingsFooter("Edits update every widget using this preset. Duplicate it to keep the current version.") }
            if failed { SettingsFooter("Couldn’t save changes.") }
        } footer: {
            VStack(spacing: 12) {
                Button("New Preset") {
                    if let uid = station.inputs.uid { editor = StationPreset(uid: uid, name: "Daily") }
                }.buttonStyle(PublicKeyStyle(.lit, fillsWidth: true)).disabled(station.inputs.uid == nil)
                Button("Add & assign a preset") { handoff = true }.dial(16)
            }.padding(.horizontal, 20).padding(.bottom, 12)
        }
        .scrollEdgeEffectHidden(true, for: .top)
        .buttonStyle(.plain)
        .onAppear(perform: reload)
        .sheet(item: $editor, onDismiss: reload) { WidgetStudio(preset: $0, library: library) }
        .sheet(isPresented: $handoff) { WidgetHandoff(library: library) }
        .confirmationDialog("Delete preset?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            presenting: deleting) { preset in
            Button("Delete", role: .destructive) {
                do { try library.remove(preset); station.watchBridge.syncSelection(); reload() } catch { failed = true }
            }
        }
    }

    private func reload() { presets = library.presets.filter { $0.uid == station.inputs.uid } }

    private func duplicate(_ preset: StationPreset) {
        var copy = preset
        copy.id = UUID()
        copy.name += " · Copy"
        do { try library.save(copy, image: library.image(for: preset)); reload() } catch { failed = true }
    }
}

struct WidgetPreview: View {
    let preset: StationPreset
    var image: CGImage?
    var size: PublicWidgetSize = .medium
    @Environment(PublicStation.self) private var station

    var body: some View {
        let source = PublicWidgetSource(snapshot: station.widgetSnapshot, endgame: station.inputs.catalog.endgame)
        let face = PublicWidgetBoard.face(source, uid: preset.uid, at: station.inputs.now)
        PublicWidgetFaceView(kind: preset.kind, face: face, size: size, preset: preset, image: image)
            .aspectRatio(size.canvas.width / size.canvas.height, contentMode: .fit)
    }
}

struct WidgetHandoff: View {
    @Environment(PublicStation.self) private var station
    var library = WidgetLibrary()
    @State var home = true
    @State private var selected: StationPreset?
    @State private var installed: PublicWidgetSize?
    @State private var editor: StationPreset?
    private var list: [StationPreset] { library.presets.filter { $0.uid == station.inputs.uid } }

    var body: some View {
        let preset = selected ?? list.first
        StationDrawer(.workspace, spacing: 16) {
            CraftHeader(title: "Add & assign preset")
            CraftTabs(items: ["Lock Screen", "Home Screen"], index: Binding(get: { home ? 1 : 0 }, set: { home = $0 == 1 }))
            ZStack {
                LinearGradient(colors: [PublicColor.lcdInk.opacity(0.16), PublicColor.sidebarGround, PublicColor.amber.opacity(0.5)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                HStack(alignment: .top, spacing: 34) {
                    if let preset {
                        VStack {
                            WidgetPreview(preset: preset.resolved(for: StationIconStore.shared.craft), image: library.image(for: preset),
                                          size: home ? .small : .rectangular).frame(width: 170)
                            if home { Text("Ridu Station").dial(12) }
                        }
                    }
                    if home, let icon = StationIcon.collection.first(where: { $0.alternateName == UIApplication.shared.alternateIconName }) {
                        VStack {
                            StationIconArt(icon: icon, side: 62, dark: false)
                            Text("Ridu Station").dial(12)
                        }
                    }
                }
            }.frame(height: 250).clipShape(.rect(cornerRadius: PublicRadius.slab))
            if let preset {
                SettingsWell {
                    CraftRow(symbol: "square.grid.2x2", title: preset.kind.title + (installed == nil ? "" : " added"),
                             detail: (home ? "Home Screen" : "Lock Screen") + (installed.map { " · " + $0.rawValue } ?? "")) {
                        if installed != nil { AccountLamp(lamp: .green, size: 8) }
                    }
                }
            }
            if list.isEmpty {
                if let uid = station.inputs.uid {
                    Button("New Preset") { editor = StationPreset(uid: uid, name: "Daily") }
                        .buttonStyle(PublicKeyStyle(.lit, fillsWidth: true))
                } else { SettingsFooter("Link a Proxy") }
            } else {
                assignment(preset)
            }
            SettingsFooter("To add another widget, hold the Home Screen, then tap Edit → Add Widget → Ridu Station.")
            SettingsFooter("For Lock Screen, hold it and tap Customize. Tap below the clock and choose Ridu Station.")
        }
        .scrollEdgeEffectHidden(true, for: .top)
        .sheet(item: $editor, onDismiss: { selected = list.first }) { WidgetStudio(preset: $0, library: library) }
        .task(id: [home.description, preset?.kind.rawValue ?? ""]) {
            installed = nil
            let widgets = try? await WidgetCenter.shared.currentConfigurations()
            guard !Task.isCancelled else { return }
            let family = widgets?.first {
                $0.kind == preset?.kind.rawValue && [.systemSmall, .systemMedium, .systemLarge].contains($0.family) == home
            }?.family
            installed = switch family {
            case .systemSmall: .small
            case .systemMedium: .medium
            case .systemLarge: .large
            case .accessoryCircular: .circular
            case .accessoryRectangular: .rectangular
            case .accessoryInline: .inline
            default: nil
            }
        }
    }

    @ViewBuilder private func assignment(_ preset: StationPreset?) -> some View {
        SettingsSection("Assign a saved preset")
        SettingsWell {
            CraftRow(symbol: "pencil", title: home ? "Hold the widget, then tap Edit Widget" : "Hold the clock, then tap Customize",
                     detail: "Choose your Proxy and a preset.") { EmptyView() }
            CraftRow(symbol: "viewfinder", title: "Preset") {
                Menu {
                    ForEach(list) { item in Button(item.name) { selected = item } }
                } label: { CraftChoice(preset?.name ?? "—") }.buttonStyle(.plain).menuIndicator(.hidden)
            }
        }
    }
}
#endif
