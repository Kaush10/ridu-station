#if DEBUG && os(iOS)
import StationCore
import StationDesignKit
import SwiftUI
import UIKit

struct ArtworkLab: View {
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss
    @State private var kind = ArtworkKind.agent
    @State private var surface = ArtworkSurface.drawer
    @State private var selected: [ArtworkKind: String] = [:]
    @State private var choosing = false
    @State private var filter = ""
    @State private var group = false
    @State private var copied = false
    private let store = ArtworkLabStore.shared

    var body: some View {
        let samples = ArtworkSample.samples(kind, in: station.codexBoard)
        let index = samples.firstIndex { $0.id == selected[kind] } ?? 0
        NavigationStack {
            VStack(spacing: 16) {
                Picker("Artwork", selection: $kind) {
                    Text("Agents").tag(ArtworkKind.agent)
                    Text("Bangboos").tag(ArtworkKind.bangboo)
                    Text("Bosses").tag(ArtworkKind.boss)
                }
                .pickerStyle(.segmented)
                if samples.indices.contains(index) {
                    let sample = samples[index]
                    let slot = ArtworkSlot(kind, surface, sample.id)
                    HStack {
                        Button("Previous", systemImage: "chevron.left") {
                            selected[kind] = samples[(index + samples.count - 1) % samples.count].id
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                        .controlSize(.large)
                        Button { choosing = true } label: {
                            HStack(spacing: 6) {
                                Text(sample.name).publicText(PublicType.rowTitle)
                                    .lineLimit(2).minimumScaleFactor(0.8)
                                Image(systemName: "chevron.down").imageScale(.small)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        Button("Next", systemImage: "chevron.right") {
                            selected[kind] = samples[(index + 1) % samples.count].id
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                        .controlSize(.large)
                    }
                    Picker("Placement", selection: $surface) {
                        Text("Drawer").tag(ArtworkSurface.drawer)
                        if kind != .boss { Text("TV").tag(ArtworkSurface.tv) }
                        Text("Gallery").tag(ArtworkSurface.gallery)
                        Text("List").tag(ArtworkSurface.list)
                    }
                    .pickerStyle(.segmented)
                    ArtworkEditor(sample: sample, slot: slot, group: $group)
                        .id(group ? slot.key + "/group" : slot.key)
                } else {
                    ContentUnavailableView("No artwork available", systemImage: "photo")
                }
            }
            .padding(.horizontal, PublicMetric.gutter)
            .padding(.vertical, 12)
            .background(PublicColor.ground)
            .navigationTitle("Art Framing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(copied ? "Copied" : "Copy edits") {
                        let encoder = JSONEncoder()
                        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
                        guard let data = try? encoder.encode(store.settings) else { return }
                        UIPasteboard.general.string = String(decoding: data, as: UTF8.self)
                        copied = true
                    }
                    .disabled(store.settings.crops.isEmpty)
                }
            }
            .task(id: copied) {
                if copied {
                    try? await Task.sleep(for: .seconds(1.6))
                    copied = false
                }
            }
            .onChange(of: kind) { _, value in
                if value == .boss && surface == .tv { surface = .drawer }
                group = false
            }
            .onChange(of: surface) { group = false }
            .sensoryFeedback(PublicHaptics.selection, trigger: selected)
            .sheet(isPresented: $choosing, onDismiss: { filter = "" }) {
                NavigationStack {
                    List(samples.filter { filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter) }) { sample in
                        Button {
                            selected[kind] = sample.id
                            choosing = false
                        } label: {
                            HStack {
                                Text(sample.name).foregroundStyle(PublicColor.text)
                                Spacer()
                                if store.settings.crops[ArtworkSlot(kind, surface, sample.id).key] != nil {
                                    Image(systemName: "crop").foregroundStyle(PublicColor.detail)
                                }
                                if samples.indices.contains(index) && sample.id == samples[index].id { Image(systemName: "checkmark") }
                            }
                        }
                    }
                    .searchable(text: $filter, prompt: "Find artwork")
                    .navigationTitle("Choose artwork")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Close", systemImage: "xmark") { choosing = false }
                        }
                    }
                }
            }
        }
    }
}

private struct ArtworkEditor: View {
    let sample: ArtworkSample
    let slot: ArtworkSlot
    @Binding var group: Bool
    @State private var draft: ArtworkCrop?
    @State private var history: [ArtworkCrop?] = []
    @State private var guides = false
    private let store = ArtworkLabStore.shared

    private var key: String { group ? slot.group : slot.key }
    private var crop: ArtworkCrop {
        draft ?? (group ? store.settings.groupDefault(for: slot, defaults: .bundled)
                        : store.settings.crop(for: slot, defaults: .bundled))
    }

    var body: some View {
        VStack(spacing: 14) {
            GeometryReader { proxy in
                let size = canvas(width: proxy.size.width)
                let zoom = min(proxy.size.width / size.width, proxy.size.height / size.height,
                               slot.surface == .list ? 5 : slot.surface == .gallery ? 2 : 1.25)
                ArtworkStage(sample: sample, surface: slot.surface)
                    .environment(\.artworkPreview, crop)
                    .environment(\.adjustingArtwork, draft != nil)
                    .frame(width: size.width, height: size.height)
                    .overlay {
                        if guides {
                            GridLines().stroke(PublicColor.white.opacity(0.45), lineWidth: 0.7 / zoom)
                        }
                    }
                    .scaleEffect(zoom)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
                    .overlay {
                        ArtworkTouchPad(frameSize: CGSize(width: size.width * zoom, height: size.height * zoom),
                                        change: { delta, scale, anchor in
                            draft = crop.moving(by: delta, zoom: scale, around: anchor)
                        }, finish: commit)
                    }
            }
            Text("Drag to position · Pinch to resize")
                .publicText(PublicType.detail)
            VStack(spacing: 14) {
                Picker("Apply to", selection: $group) {
                    Text("This image").tag(false)
                    Text("Group default").tag(true)
                }
                .pickerStyle(.segmented)
                HStack {
                    Button("Undo", systemImage: "arrow.uturn.backward") {
                        guard let prior = history.popLast() else { return }
                        store.save(prior, for: key)
                    }
                    .disabled(history.isEmpty)
                    Spacer()
                    nudge(horizontal: true)
                    nudge(horizontal: false)
                    Spacer()
                    Button("Guides", systemImage: guides ? "grid.circle.fill" : "grid") { guides.toggle() }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                HStack(spacing: 12) {
                    Image(systemName: "magnifyingglass")
                    Slider(value: Binding(get: { crop.scale }, set: { scale in
                        draft = crop.moving(by: .zero, zoom: scale / crop.scale, around: CGPoint(x: 0.5, y: 0.5))
                    }), in: 0.25...4, step: 0.01, onEditingChanged: { if !$0 { commit() } })
                    Text(percent(crop.scale)).monospacedDigit().frame(width: 54, alignment: .trailing)
                }
                Button(group ? "Reset group default" : "Reset image") { save(nil) }
                    .buttonStyle(.publicKey(.metal, fillsWidth: true))
                    .disabled(store.settings.crops[key] == nil)
            }
            .padding(14)
            .background(PublicColor.recess, in: .rect(cornerRadius: 20))
            Text(group ? "Applies to this placement for current and future images. Individual edits take priority."
                       : "Auto-saves on this device. Copy edits to share your framing.")
                .publicText(PublicType.detail)
                .multilineTextAlignment(.center)
                .lineLimit(2, reservesSpace: true)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func nudge(horizontal: Bool) -> some View {
        let value = horizontal ? crop.x : crop.y
        return HStack(spacing: 0) {
            nudgeButton(horizontal: horizontal, forward: false)
            Text("\(horizontal ? "X" : "Y") \(Double(value).formatted(.percent.precision(.fractionLength(0...1))))")
                .fixedPublicFont(.lcd(11, .medium))
                .foregroundStyle(PublicColor.figureDim)
                .lineLimit(1).minimumScaleFactor(0.65)
                .frame(maxWidth: .infinity)
            nudgeButton(horizontal: horizontal, forward: true)
        }
        .buttonStyle(.plain)
        .imageScale(.small)
        .frame(minHeight: 40)
    }

    private func nudgeButton(horizontal: Bool, forward: Bool) -> some View {
        let direction = horizontal ? (forward ? "right" : "left") : (forward ? "down" : "up")
        return Button {
            let step: CGFloat = forward ? 0.005 : -0.005
            let delta = CGSize(width: horizontal ? step : 0, height: horizontal ? 0 : step)
            save(crop.moving(by: delta, zoom: 1, around: .zero))
        } label: {
            Image(systemName: "chevron." + direction)
                .frame(width: 30, height: 40)
                .contentShape(.rect)
        }
        .accessibilityLabel("Move " + direction)
    }

    private func canvas(width: CGFloat) -> CGSize {
        switch slot.surface {
        case .drawer:
            switch slot.kind {
            case .agent: CGSize(width: width - 8, height: 208)
            case .bangboo: CGSize(width: width, height: 232)
            case .boss: CGSize(width: width, height: 248)
            }
        case .tv: CGSize(width: AgentsOnDeckLayout.screenWidth, height: AgentsOnDeckLayout.screenHeight)
        case .gallery: CGSize(width: (width - 2 * DeckBand.gap) / 3, height: DeckCell.grid.height)
        case .list: CGSize(width: DeckMorph.avatar, height: DeckMorph.avatar)
        }
    }

    private func percent(_ value: CGFloat) -> String { "\(Int((value * 100).rounded()))%" }

    private func commit() {
        if let draft { save(draft) }
        draft = nil
    }

    private func save(_ next: ArtworkCrop?) {
        let old = store.settings.crops[key]
        guard next != old else { return }
        history.append(old)
        store.save(next, for: key)
    }
}

nonisolated private struct GridLines: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for fraction: CGFloat in [1 / 3, 2 / 3] {
            path.move(to: CGPoint(x: rect.width * fraction, y: 0))
            path.addLine(to: CGPoint(x: rect.width * fraction, y: rect.height))
            path.move(to: CGPoint(x: 0, y: rect.height * fraction))
            path.addLine(to: CGPoint(x: rect.width, y: rect.height * fraction))
        }
        return path
    }
}
#endif
