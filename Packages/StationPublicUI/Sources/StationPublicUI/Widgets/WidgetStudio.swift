#if os(iOS)
import StationCore
import StationDesignKit
import SwiftUI
// Xcode 26.3 with the standalone Swift toolchain misses the automatic PhotosUI overlay.
import _PhotosUI_SwiftUI

struct CraftChoice: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        HStack(spacing: 6) {
            Text(title).dial(16, .semibold)
            Image(systemName: "chevron.up.chevron.down").dial(11, .semibold, PublicColor.figureDim)
        }.frame(minHeight: 40).contentShape(Rectangle())
    }
}

struct CraftTabs: View {
    let items: [String]
    @Binding var index: Int

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items.indices, id: \.self) { i in
                Button { index = i } label: {
                    Text(items[i]).dial(14).frame(maxWidth: .infinity, minHeight: 34)
                        .background(index == i ? PublicColor.inactiveMetal : Color.clear, in: Capsule())
                }
                .buttonStyle(.plain).accessibilityAddTraits(index == i ? .isSelected : [])
            }
        }.padding(3).publicSurface(.well(radius: 22))
            .sensoryFeedback(PublicHaptics.selection, trigger: index)
    }
}

struct WidgetStudio: View {
    enum Step: Int {
        case art, data, frame
        #if RIDU_PAID_PASS && !RIDU_LOCAL_ICONS
        case unlock
        #endif
    }
    @State var preset: StationPreset
    @State var step = Step.art
    @State private var size = PublicWidgetSize.medium
    @State private var photo: PhotosPickerItem?
    @State private var image: CGImage?
    @State private var origin: CGPoint?
    @State private var previewSize = CGSize.zero
    @State private var error: String?
    @State private var loading = false
    @State private var editingName = false
    @State private var artRequest: Task<Void, Never>?
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced
    var library = WidgetLibrary()
    #if RIDU_PAID_PASS && !RIDU_LOCAL_ICONS
    private let store = StationIconStore.shared
    private var purchasing: Bool { store.operation == .purchase }
    private var locked: Bool { preset.frame.paid && !store.craft.collections.contains(.frames) }
    #else
    private let purchasing = false
    #endif
    private var agent: CatalogAgent? {
        let catalog = station.inputs.catalog
        return preset.agent.flatMap { catalog.agent($0) } ?? catalog.agents.first
    }

    var body: some View {
        StationDrawer(.workspace, spacing: 10, dismissDisabled: purchasing) {
            SettingsHeader(title: "Widget Studio")
            HStack {
                Menu {
                    ForEach(PublicWidgetKind.allCases, id: \.self) { kind in
                        Button(kind.title) { preset.kind = kind }
                    }
                } label: { CraftChoice(preset.kind.title) }
                Spacer()
                Menu {
                    ForEach([PublicWidgetSize.small, .medium, .large], id: \.self) { value in
                        Button(value.rawValue) { size = value }
                    }
                } label: { CraftChoice(size.rawValue) }
            }.buttonStyle(.plain).menuIndicator(.hidden)
            WidgetPreview(preset: preset, image: image, size: size)
                .frame(maxWidth: size == .small ? 170 : size == .large ? 235 : .infinity)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { previewSize = $0 }
                .frame(maxWidth: .infinity).contentShape(Rectangle())
                .overlay { if step == .art && preset.art != .hardware { cropGuide } }
                .overlay { if loading { ProgressView().tint(PublicColor.text) } }
                .gesture(crop, isEnabled: step == .art && image != nil)
            if let error { SettingsFooter(error) }
            switch step {
            case .art: art
            case .data: data
            case .frame: frames
            #if RIDU_PAID_PASS && !RIDU_LOCAL_ICONS
            case .unlock:
                CraftTicket(title: "Widget Frames", detail: "Four frame families / Lifetime", code: "WF")
                Text("Keep this crop with Chamfer, Random Play, Smoked Acrylic or Contact Print.")
                    .publicText(PublicType.rowTitle)
                SettingsFooter("Art and personal photos stay free.")
                StoreFeedback(store: store)
            #endif
            }
        } footer: {
            VStack(spacing: 10) {
                switch step {
                case .art: key("Data & Display") { step = .data }
                case .data: key("Choose a frame") { step = .frame }
                #if RIDU_PAID_PASS && !RIDU_LOCAL_ICONS
                case .frame:
                    key(locked ? priced("View Widget Frames", .collection(.frames)) : "Save Preset") {
                        if locked { step = .unlock } else { editingName = true }
                    }
                    if locked { free }
                case .unlock:
                    if locked {
                        key(priced("Unlock Widget Frames", .collection(.frames))) { buy(.collection(.frames)) }
                        free
                        Button("Restore Purchases") { Task { await store.restore() } }.dial(15)
                    } else { key("Save Preset") { editingName = true } }
                #else
                case .frame: key("Save Preset") { editingName = true }
                #endif
                }
            }
            #if RIDU_PAID_PASS && !RIDU_LOCAL_ICONS
            .disabled(store.busy)
            #endif
            .disabled(loading).padding(.horizontal, 20).padding(.bottom, 12)
        }
        .scrollEdgeEffectHidden(true, for: .top)
        .onAppear {
            image = library.image(for: preset)
            if preset.agent == nil { preset.agent = agent?.id }
        }
        .onDisappear { artRequest?.cancel() }
        #if RIDU_PAID_PASS && !RIDU_LOCAL_ICONS
        .task { if store.displayPrice(for: .collection(.frames)) == nil { await store.load() } }
        #endif
        .onChange(of: photo) { if photo != nil { choose(.photo) } }
        .sensoryFeedback(PublicHaptics.selection, trigger: preset.frame)
        .sensoryFeedback(PublicHaptics.detent, trigger: step)
        .animation(reduced ? nil : PublicMotion.headFade, value: step)
        .alert("Save Preset", isPresented: $editingName) {
            TextField("Name", text: $preset.name)
            Button("Cancel", role: .cancel) {}
            Button("Save") { save() }.disabled(preset.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func key(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action).buttonStyle(PublicKeyStyle(.lit, fillsWidth: true))
    }

    #if RIDU_PAID_PASS && !RIDU_LOCAL_ICONS
    private func priced(_ action: String, _ offer: StationIconOffer) -> String {
        action + (store.displayPrice(for: offer).map { " · " + $0 } ?? "")
    }

    private var free: some View {
        Button(step == .frame ? "Save with Full Bleed" : "Keep Full Bleed for free") { preset.frame = .bleed; editingName = true }.dial(15)
    }

    private func buy(_ offer: StationIconOffer) {
        Task {
            if store.displayPrice(for: offer) == nil { await store.load() }
            await store.purchase(offer)
        }
    }
    #endif

    private func save() {
        #if RIDU_PAID_PASS && !RIDU_LOCAL_ICONS
        guard !locked else { return }
        #endif
        guard preset.uid == station.inputs.uid else { return }
        guard preset.art == .hardware || image != nil else {
            error = "Choose artwork or Hardware Only."
            step = .art
            return
        }
        do {
            try library.save(preset, image: image)
            station.watchBridge.syncSelection()
            dismiss()
        }
        catch { self.error = "Couldn’t save this preset." }
    }

    private var cropGuide: some View {
        ZStack {
            ForEach([0, 90, 180, 270], id: \.self) { degrees in
                Path { path in
                    path.addLines([CGPoint(x: 0, y: 12), .zero, CGPoint(x: 12, y: 0)])
                }.stroke(PublicColor.white, lineWidth: 1.5).rotationEffect(.degrees(Double(degrees)))
            }
        }.frame(width: 87, height: 87).allowsHitTesting(false)
    }

    private var crop: some Gesture {
        DragGesture().onChanged { value in
            let start = origin ?? CGPoint(x: preset.x, y: preset.y)
            origin = start
            preset.x = min(0.55, max(-0.55, start.x + value.translation.width / max(1, previewSize.width)))
            preset.y = min(0.55, max(-0.55, start.y + value.translation.height / max(1, previewSize.height * (size == .large ? 165 / 382 : 1))))
        }.onEnded { _ in origin = nil }
    }

    @ViewBuilder private var art: some View {
        CropSlider(zoom: $preset.zoom)
        Text("ART SOURCE").publicText(PublicType.kicker)
        SettingsWell {
            ForEach(StationPreset.Art.allCases, id: \.self) { art in
                HStack {
                    if art == .photo {
                        PhotosPicker(selection: $photo, matching: .images) {
                            Label("Custom Photo", systemImage: "photo").frame(maxWidth: .infinity, alignment: .leading)
                        }.dial(16)
                    } else { Button { choose(art) } label: { sourceLabel(art) } }
                    if art == preset.art && (art == .mindscape || art == .portrait) {
                        Menu {
                            ForEach(station.inputs.catalog.agents, id: \.id) { item in
                                Button(item.name) { preset.agent = item.id; choose(art) }
                            }
                        } label: { CraftChoice(agent?.name ?? "—") }.menuIndicator(.hidden)
                    } else { Image(systemName: "chevron.right").dial(12) }
                }.frame(minHeight: 43)
            }
        }.buttonStyle(.plain)
        SettingsWell {
            HStack {
                Text("Edge scrim"); Spacer()
                Button { preset.darkEdges.toggle() } label: { CraftChoice(preset.darkEdges ? "Dark" : "Auto") }
            }.frame(minHeight: 43)
            Button {
                preset.maskAll.toggle()
                if preset.art == .boss { choose(.boss) }
            } label: {
                HStack { Text("Boss spoiler mask"); Spacer(); Text(preset.maskAll ? "All" : "???"); Image(systemName: "lock") }
                    .frame(minHeight: 43)
            }
        }.buttonStyle(.plain).dial(15)
    }

    private func sourceLabel(_ art: StationPreset.Art) -> some View {
        let symbol = switch art {
        case .mindscape: "square.3.layers.3d"
        case .portrait: "person"
        case .photo: "photo"
        case .hardware: "cpu"
        case .boss: "shield"
        }
        return Label(art.rawValue, systemImage: symbol).dial(16).frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
    }

    private func choose(_ art: StationPreset.Art) {
        artRequest?.cancel()
        preset.art = art
        if art != .hardware && preset.frame == .stock { preset.frame = .bleed }
        preset.bossCycle = nil
        preset.bossName = nil
        error = nil
        image = nil
        loading = art != .hardware
        guard loading else { return }
        artRequest = Task {
            let result: CGImage?
            if art == .photo {
                let bytes = try? await photo?.loadTransferable(type: Data.self)
                result = await Task.detached { bytes.flatMap { WidgetLibrary.decode($0) } }.value
            } else {
                let url: URL?
                switch art {
                case .portrait: url = agent?.portrait
                case .mindscape: url = try? await agent?.mindscapeURL()
                case .boss:
                    let cycle = station.widgetSnapshot?.profile(preset.uid)?.endgame?.assault
                    preset.bossCycle = cycle?.cycleID
                    if let cycle, cycle.closes > station.inputs.now, let name = cycle.runs?.first?.name, !preset.maskAll {
                        preset.bossName = name
                        url = station.inputs.catalog.bossPortrait(named: name)
                    } else { url = nil }
                case .photo, .hardware: url = nil
                }
                if let url, !Task.isCancelled {
                    result = await PublicImageCache.shared.image(for: url, maxPixelSize: WidgetLibrary.storageMaxPixelSize)
                } else { result = nil }
            }
            guard !Task.isCancelled else { return }
            loading = false
            image = result
            if result == nil {
                error = art == .boss ? "???" : "Couldn’t load artwork."
                preset.art = .hardware
                preset.bossCycle = nil
                preset.bossName = nil
            }
        }
    }

    @ViewBuilder private var data: some View {
        section("Data & Display", back: .art)
        SettingsWell {
            choice("Pinned weekly", $preset.weekly)
            Toggle(isOn: $preset.reserve) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Reserve Battery")
                    Text("Estimate after an observed cap").publicText(PublicType.detail)
                }
            }.frame(height: 56)
            Toggle("Show 2× when active", isOn: $preset.bonus).frame(height: 54)
        }.dial(16)
        Text("ENDGAME PRESETS").publicText(PublicType.kicker).padding(.top, 12)
        SettingsWell {
            choice("Focus", $preset.focus)
            Toggle("Show scores", isOn: $preset.scores).frame(height: 54)
        }.dial(16)
        SettingsFooter("Hidden bosses always read ???")
    }

    private func section(_ label: String, back: Step) -> some View {
        Button { step = back } label: {
            Label(label.uppercased(), systemImage: "chevron.left").publicText(PublicType.kicker)
        }.buttonStyle(.plain).frame(minHeight: 38)
    }

    private func choice<Value: CaseIterable & RawRepresentable & Hashable>(_ label: String, _ value: Binding<Value>) -> some View
    where Value.RawValue == String {
        HStack {
            Text(label)
            Spacer()
            Menu {
                ForEach(Array(Value.allCases), id: \.self) { option in
                    Button(option.rawValue) { value.wrappedValue = option }
                }
            } label: { CraftChoice(value.wrappedValue.rawValue) }.buttonStyle(.plain).menuIndicator(.hidden)
        }.frame(minHeight: 48)
    }

    @ViewBuilder private var frames: some View {
        HStack {
            section("Frame library", back: .data)
            Spacer()
            if preset.art == .mindscape || preset.art == .portrait {
                Menu {
                    ForEach(station.inputs.catalog.agents, id: \.id) { item in
                        Button(item.name) { preset.agent = item.id; choose(preset.art) }
                    }
                } label: { CraftChoice(agent?.name ?? "—") }.menuIndicator(.hidden).buttonStyle(.plain)
            }
        }
        #if RIDU_PAID_PASS && !RIDU_LOCAL_ICONS
        FrameGrid(preset: $preset, image: image, owned: store.craft.collections.contains(.frames))
        if preset.frame == .chamfer {
            HStack {
                Text("Chamfer").publicText(PublicType.rowTitle)
                Spacer()
                Button { preset.graphite.toggle() } label: { CraftChoice(preset.graphite ? "Graphite" : "Aluminum") }
            }.buttonStyle(.plain)
            SettingsFooter("Switch between brushed aluminum and graphite.")
        }
        #else
        FrameGrid(preset: $preset, image: image)
        #endif
    }
}

struct FrameGrid: View {
    @Binding var preset: StationPreset
    let image: CGImage?
    #if RIDU_PAID_PASS && !RIDU_LOCAL_ICONS
    let owned: Bool
    static let frames = StationPreset.Frame.allCases
    #else
    static let frames = StationPreset.Frame.allCases.filter { !$0.paid }
    #endif

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: min(Self.frames.count, 3)), spacing: 18) {
            ForEach(Self.frames, id: \.self) { frame in
                Button { preset.frame = frame } label: {
                    VStack(spacing: 4) {
                        WidgetPreview(preset: sample(frame), image: frame == .stock ? nil : image)
                            .padding(2).background(frame == preset.frame ? PublicColor.aluminum : Color.clear,
                                                   in: .rect(cornerRadius: 10))
                        Text(frame.rawValue).dial(13, .semibold)
                        #if RIDU_PAID_PASS && !RIDU_LOCAL_ICONS
                        Text(frame.paid ? (owned ? "Owned" : "In pack") : "Free")
                            .dial(12, .regular, frame.paid && !owned ? PublicColor.detail : PublicColor.lcdInk)
                        #endif
                    }
                }.buttonStyle(.plain)
            }
        }.padding(14).publicSurface(.well(radius: PublicRadius.slab))
    }

    private func sample(_ frame: StationPreset.Frame) -> StationPreset {
        var copy = preset
        copy.frame = frame
        return copy
    }
}
#endif
