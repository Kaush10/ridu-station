#if DEBUG && os(iOS)
import SwiftUI

/// Throwaway on-device tuner for the head. Debug builds only; removed once the feel is locked.
struct HeadTunerPanel: View {
    private static let label = PublicTextStyle(11, .semibold, color: PublicColor.detail, maxScale: 1)
    private static let value = PublicTextStyle(11, tabular: true, color: PublicColor.text, maxScale: 1)
    private static let heading = PublicTextStyle(10, .bold, tracking: 0.08, color: PublicColor.muted, maxScale: 1)
    private static let chip = PublicTextStyle(12, .semibold, color: PublicColor.text, maxScale: 1)

    var body: some View {
        let tuner = HeadTuner.shared
        Group {
            switch tuner.panel {
            case .closed:
                HStack {
                    Spacer()
                    key("slider.horizontal.3") { tuner.panel = .open }
                }
            case .mini:
                VStack(spacing: 8) {
                    presets
                    HStack(spacing: 8) {
                        speedChip
                        copyChip
                        Spacer()
                        key("chevron.up") { tuner.panel = .open }
                        key("xmark") { tuner.panel = .closed }
                    }
                }
                .padding(10)
                .background(card)
            case .open:
                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Text(tuner.tune.preset).publicText(Self.chip)
                        Spacer()
                        speedChip
                        copyChip
                        chipButton("Reset") { reset() }
                        key("chevron.down") { tuner.panel = .mini }
                        key("xmark") { tuner.panel = .closed }
                    }
                    presets
                    ScrollView {
                        controls.padding(.bottom, 12)
                    }
                    .scrollIndicators(.hidden)
                    .frame(maxHeight: 330)
                }
                .padding(12)
                .background(card)
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 4)
    }

    private var card: some View {
        PublicColor.ground
            .clipShape(.rect(cornerRadius: PublicRadius.head * 0.6))
    }

    private var presets: some View {
        HStack(spacing: 6) {
            ForEach(HeadTune.presets, id: \.preset) { preset in
                let on = HeadTuner.shared.tune.preset.hasPrefix(preset.preset)
                Button { HeadTuner.shared.pick(preset) } label: {
                    Text(preset.preset)
                        .publicText(Self.chip)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(on ? PublicColor.up.opacity(0.32) : PublicColor.text.opacity(0.08), in: .capsule)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var speedChip: some View {
        let slow = HeadTuner.shared.speed < 1
        return chipButton(slow ? "¼×" : "1×", lit: slow) { HeadTuner.shared.speed = slow ? 1 : 0.25 }
    }

    private var copyChip: some View {
        ShareLink(item: HeadTuner.shared.tune.constants) {
            Text("Copy")
                .publicText(Self.chip)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(PublicColor.text.opacity(0.08), in: .capsule)
        }
        .buttonStyle(.plain)
    }

    private func reset() {
        let name = HeadTuner.shared.tune.preset.replacingOccurrences(of: "*", with: "")
        HeadTuner.shared.pick(HeadTune.presets.first { $0.preset == name } ?? HeadTune())
    }

    @ViewBuilder
    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            section("SLAB")
            Picker("Slab", selection: bind(\.slab)) {
                ForEach(HeadTune.Slab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            section("SPRING")
            slider("Response", \.response, 0.15...0.8, step: 0.01)
            slider("Damping", \.damping, 0.5...1.1, step: 0.01)
            slider("End damping", \.endDamping, 0.5...1.1, step: 0.01)

            section("DRAG")
            slider("Rubber", \.rubber, 0.1...1.2, step: 0.01)
            slider("Stretch", \.stretch, 8...160, step: 1)
            slider("Flick", \.flick, 150...1500, step: 10)
            slider("Open pull", \.threshold, 20...120, step: 1)
            slider("Catch", \.catchStrength, 0...1, step: 0.05)
            slider("Catch radius", \.catchRadius, 6...60, step: 1)

            section("CLICKS")
            toggle("Click on cross", \.crossClick)
            tapPicker(\.crossTap)
            slider("Cross power", \.crossIntensity, 0.1...1, step: 0.05)
            toggle("Lamp on cross", \.crossGlint)
            tapPicker(\.landTap)
            slider("Land power", \.landIntensity, 0.1...1, step: 0.05)

            section("UNDER THE BAR")
            toggle("Frosted bar", \.underBar)
            slider("Frost reach", \.fogReach, 0...1, step: 0.05)
            slider("Frost spill", \.fogSpill, 0...48, step: 1)
            slider("Frost tint", \.fogTint, 0...1, step: 0.05)
            slider("Foot feather", \.footFeather, 0...60, step: 1)

            section("DEEPEN")
            toggle("Steady swap", \.steadySwap)
            slider("Swap share", \.swapShare, 0.05...1, step: 0.05)

            section("LAMP")
            toggle("Steady lamp", \.steadyLamp)
            slider("Flash length", \.flashLength, 0.1...1, step: 0.02)

            section("BACKDROP")
            slider("Dim", \.dim, 0...0.8, step: 0.01)
            slider("Dim deep", \.expandedDim, 0...0.8, step: 0.01)
            slider("Blur", \.blur, 0...20, step: 0.5)
            slider("Blur deep", \.expandedBlur, 0...24, step: 0.5)
            slider("Recede", \.recede, 0...0.1, step: 0.005)
        }
    }

    private func bind<T>(_ path: WritableKeyPath<HeadTune, T>) -> Binding<T> {
        Binding(get: { HeadTuner.shared.tune[keyPath: path] },
                set: { new in HeadTuner.shared.edit { $0[keyPath: path] = new } })
    }

    private func section(_ title: String) -> some View {
        Text(title).publicText(Self.heading).padding(.top, 8)
    }

    private func slider<V: BinaryFloatingPoint>(_ name: String, _ path: WritableKeyPath<HeadTune, V>,
                                                _ range: ClosedRange<V>, step: V) -> some View
        where V.Stride: BinaryFloatingPoint {
        HStack(spacing: 8) {
            Text(name).publicText(Self.label).frame(width: 84, alignment: .leading)
            Slider(value: bind(path), in: range, step: V.Stride(step))
                .tint(PublicColor.up)
            Text(String(format: "%.2f", Double(HeadTuner.shared.tune[keyPath: path])))
                .publicText(Self.value)
                .frame(width: 44, alignment: .trailing)
        }
    }

    private func toggle(_ name: String, _ path: WritableKeyPath<HeadTune, Bool>) -> some View {
        Toggle(isOn: bind(path)) { Text(name).publicText(Self.label) }
            .tint(PublicColor.up)
    }

    private func tapPicker(_ path: WritableKeyPath<HeadTune, HeadTune.Tap>) -> some View {
        Picker("Tap", selection: bind(path)) {
            ForEach(HeadTune.Tap.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
    }

    private func chipButton(_ title: String, lit: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .publicText(Self.chip)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(lit ? PublicColor.up.opacity(0.32) : PublicColor.text.opacity(0.08), in: .capsule)
        }
        .buttonStyle(.plain)
    }

    private func key(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .fixedPublicFont(.symbol(14, .semibold))
                .foregroundStyle(PublicColor.text)
                .frame(width: 36, height: 36)
                .background(PublicColor.ground.opacity(0.9), in: .circle)
        }
        .buttonStyle(.plain)
    }
}
#endif
