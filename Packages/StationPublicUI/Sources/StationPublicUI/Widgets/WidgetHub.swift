#if os(iOS)
import StationCore
import StationDesignKit
import SwiftUI
import WidgetKit

struct WidgetSettings: View {
    @Environment(PublicStation.self) private var station
    @State private var hub = false
    @State private var count = 0
    private let library = WidgetLibrary()

    var body: some View {
        SettingsDestination(symbol: "square.grid.2x2", title: "Widgets",
                            value: count == 0 ? nil : count == 1 ? "1 preset" : "\(count) presets") {
            hub = true
        }
        .sheet(isPresented: $hub, onDismiss: reload) { WidgetHub(library: library) }
        .onAppear(perform: reload)
    }

    private func reload() {
        count = library.presets.count { $0.uid == station.inputs.uid }
    }
}

struct WatchSettings: View {
    @Environment(PublicStation.self) private var station

    var body: some View {
        let pairing = station.watchBridge.pairing
        HStack(spacing: 8) {
            SettingsLabel(symbol: "applewatch", title: "Apple Watch",
                          detail: pairing.lastSyncedAt.map { "Last sync " + $0.formatted(date: .omitted, time: .shortened) })
            if pairing.isWatchAppInstalled {
                Button {
                    station.watchBridge.syncNow()
                } label: {
                    Label("Sync", systemImage: "arrow.triangle.2.circlepath")
                        .labelStyle(.iconOnly)
                        .frame(width: PublicMetric.tap, height: PublicMetric.tap)
                        .contentShape(.circle)
                }
                .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
                .stationInteractiveGlass(in: Circle())
            } else {
                Text(pairing.isPaired ? "Paired" : "Not paired").publicText(PublicType.detail)
            }
        }
    }
}

private extension StationPreset {
    @MainActor var forDisplay: StationPreset {
        #if RIDU_PAID_PASS
        resolved(for: StationIconStore.shared.craft)
        #else
        resolved(for: StationCraft(verified: []))
        #endif
    }
}

struct WidgetHub: View {
    @Environment(PublicStation.self) private var station
    @State private var presets: [StationPreset] = []
    @State private var reads = 0
    @State private var installed = 0
    @State private var editor: StationPreset?
    @State private var handoff = false
    @State private var deleting: StationPreset?
    @State private var failed = false
    var library = WidgetLibrary()

    var body: some View {
        StationDrawer(.fitted, spacing: 14) {
            SettingsHeader(title: "Widgets", subtitle: installed > 0 ? "\(installed) on your Home Screen" : nil)
            if presets.isEmpty {
                if let uid = station.inputs.uid {
                    WidgetPreview(preset: StationPreset(uid: uid, name: "Daily"))
                        .frame(maxWidth: 340)
                        .frame(maxWidth: .infinity)
                } else {
                    SettingsFooter("Link a Proxy to create a preset.")
                }
            }
            VStack(spacing: 12) {
                Button("New Preset") {
                    if let uid = station.inputs.uid { editor = StationPreset(uid: uid, name: "Daily") }
                }.buttonStyle(PublicKeyStyle(.lit, fillsWidth: true)).disabled(station.inputs.uid == nil)
                Button(presets.isEmpty ? "How to add a widget" : "Add & assign a preset") { handoff = true }
                    .buttonStyle(PublicKeyStyle(.metal, fillsWidth: true))
            }

            if !presets.isEmpty {
                Text("Saved presets").publicText(PublicType.rowTitle).accessibilityAddTraits(.isHeader)
            }
            ForEach(presets) { preset in
                SettingsWell {
                    HStack(spacing: 14) {
                        SavedWidgetPreview(preset: preset.forDisplay, library: library, read: reads,
                                           maxPixelSize: WidgetLibrary.hubPreviewMaxPixelSize)
                            .frame(width: 112)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(preset.name).publicText(PublicType.rowTitle)
                            Text("\(preset.kind.title) · All sizes").publicText(PublicType.detail)
                        }
                        Spacer(minLength: 0)
                    }.padding(.vertical, 9)
                    HStack {
                        Button { editor = preset.forDisplay } label: { Label("Edit", systemImage: "pencil") }
                        Spacer()
                        Button { duplicate(preset) } label: { Label("Duplicate", systemImage: "square.on.square") }
                        Spacer()
                        Button { deleting = preset } label: {
                            Label("Delete", systemImage: "trash").foregroundStyle(PublicColor.down)
                        }
                    }.dial(14).frame(minHeight: 44)
                }
            }
            if !presets.isEmpty { SettingsFooter("Edits apply to every widget using the preset.") }
            if failed { SettingsFooter("Couldn’t save changes.") }
        }
        .scrollEdgeEffectHidden(true, for: .top)
        .buttonStyle(.plain)
        .onAppear(perform: reload)
        .task {
            let widgets = try? await WidgetCenter.shared.currentConfigurations()
            installed = widgets?.count { [.systemSmall, .systemMedium, .systemLarge].contains($0.family) } ?? 0
        }
        .sheet(item: $editor, onDismiss: reload) { WidgetStudio(preset: $0, library: library) }
        .sheet(isPresented: $handoff, onDismiss: reload) { WidgetHandoff(library: library) }
        .confirmationDialog("Delete preset?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            presenting: deleting) { preset in
            Button("Delete", role: .destructive) {
                do { try library.remove(preset); station.watchBridge.syncSelection(); reload() } catch { failed = true }
            }
        }
    }

    private func reload() {
        presets = library.presets.filter { $0.uid == station.inputs.uid }
        reads += 1
    }

    private func duplicate(_ preset: StationPreset) {
        var copy = preset.forDisplay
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

/// Reads a saved preset's art off the main thread, once per `read` instead of on every redraw.
private struct SavedWidgetPreview: View {
    let preset: StationPreset
    let library: WidgetLibrary
    let read: Int
    let maxPixelSize: Int
    var size: PublicWidgetSize = .medium
    @State private var image: CGImage?

    var body: some View {
        WidgetPreview(preset: preset, image: image, size: size)
            .task(id: [read, maxPixelSize]) {
                guard maxPixelSize > 0 else { return }
                let art = await library.loadImage(for: preset, maxPixelSize: maxPixelSize)
                if !Task.isCancelled { image = art }
            }
    }
}

struct WidgetHandoff: View {
    @Environment(PublicStation.self) private var station
    var library = WidgetLibrary()
    @State var home = true
    @State private var selected: StationPreset?
    @State private var installed: PublicWidgetSize?
    @State private var editor: StationPreset?
    @State private var list: [StationPreset] = []
    @State private var reads = 0

    var body: some View {
        let preset = selected ?? list.first
        StationDrawer(.workspace, spacing: 16) {
            SettingsHeader(title: list.isEmpty ? "Add a widget" : "Add & assign preset")
            CraftTabs(items: ["Lock Screen", "Home Screen"], index: Binding(get: { home ? 1 : 0 }, set: { home = $0 == 1 }))
            ZStack {
                LinearGradient(colors: [PublicColor.lcdInk.opacity(0.16), PublicColor.sidebarGround, PublicColor.amber.opacity(0.5)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                HStack(alignment: .top, spacing: 34) {
                    if let preset {
                        VStack {
                            let previewSize: PublicWidgetSize = home ? .small : .rectangular
                            let display = preset.forDisplay
                            SavedWidgetPreview(preset: display, library: library, read: reads,
                                               maxPixelSize: previewSize.backdropMaxPixelSize,
                                               size: previewSize)
                                .id(display.id)
                                .frame(width: 170)
                            if home { Text("Ridu Station").dial(12) }
                        }
                    }
                    #if RIDU_PAID_PASS
                    if home, let icon = StationIcon.collection.first(where: { $0.alternateName == UIApplication.shared.alternateIconName }) {
                        VStack {
                            StationIconArt(icon: icon, side: 62, dark: false)
                            Text("Ridu Station").dial(12)
                        }
                    }
                    #endif
                }
            }.frame(height: 250).clipShape(.rect(cornerRadius: PublicRadius.slab))
            if let preset {
                SettingsWell {
                    HStack {
                        SettingsLabel(symbol: "square.grid.2x2", title: preset.kind.title + (installed == nil ? "" : " added"),
                                      detail: (home ? "Home Screen" : "Lock Screen") + (installed.map { " · " + $0.rawValue } ?? ""))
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
            SettingsFooter(home ? "Hold the Home Screen, then tap Edit → Add Widget → Ridu Station."
                                : "Hold the Lock Screen, tap Customize, then tap below the clock and choose Ridu Station.")
        }
        .scrollEdgeEffectHidden(true, for: .top)
        .onAppear(perform: reload)
        .sheet(item: $editor, onDismiss: { reload(); selected = list.first }) { WidgetStudio(preset: $0, library: library) }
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

    private func reload() {
        list = library.presets.filter { $0.uid == station.inputs.uid }
        reads += 1
    }

    @ViewBuilder private func assignment(_ preset: StationPreset?) -> some View {
        SettingsSection("Assign a saved preset")
        SettingsWell {
            SettingsLabel(symbol: "pencil", title: home ? "Hold the widget, then tap Edit Widget" : "Hold the clock, then tap Customize",
                          detail: "Choose your Proxy and a preset.")
            HStack {
                SettingsLabel(symbol: "viewfinder", title: "Preset")
                Menu {
                    ForEach(list) { item in Button(item.name) { selected = item } }
                } label: { CraftChoice(preset?.name ?? "—") }.buttonStyle(.plain).menuIndicator(.hidden)
            }
        }
    }
}
#endif
