#if DEBUG || TESTFLIGHT
#if os(iOS)
import StationDesignKit
import SwiftUI

/// The app's own aluminum and graphite keys on the First Signal surface, to press and compare. No key does real work.
struct CeremonyLabKeys: View {
    @Environment(\.dismiss) private var dismiss
    @State private var state = CeremonyLabKeyState.ready
    @State private var surface = StationSheetSurface.solid
    @State private var runsOnPress = false
    @State private var presses = 0

    var body: some View {
        // A scroll view delays touch-down, so the keys sit in one only when the page can't fit.
        ViewThatFits(in: .vertical) {
            page
            ScrollView { page }
                .scrollIndicators(.hidden)
                .pausesOLEDChromaWhileScrolling()
        }
        .background(PublicColor.chromeGraphiteLit.ignoresSafeArea())
        .environment(\.stationSheetSurface, .solid)
        .preferredColorScheme(.dark)
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 0) {
            StationDrawerHeader("Keys", subtitle: "Press, hold, or drag off to cancel.") {
                Button("Close", systemImage: "xmark", role: .close) { dismiss() }
                    .labelStyle(.iconOnly)
                    .tint(PublicColor.text)
                    .frame(width: PublicMetric.tap, height: PublicMetric.tap)
                    .glassEffect()
                    .accessibilityIdentifier("public.lab.keys.close")
            }
            Spacer(minLength: 28)
            keys.environment(\.stationSheetSurface, surface)
            Spacer(minLength: 28)
            controls
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 20)
    }

    private var keys: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("55 pt").publicText(PublicType.detail)
            key(.lit)
            key(.metal)
            Text("Compact").publicText(PublicType.detail)
                .padding(.top, 16)
            HStack(spacing: 12) {
                key(.lit, compact: true)
                key(.metal, compact: true)
            }
        }
    }

    private func key(_ kind: PublicKeyKind, compact: Bool = false) -> some View {
        CeremonyLabKey(kind: kind, compact: compact, state: state, runsOnPress: runsOnPress) { presses += 1 }
    }

    private var controls: some View {
        VStack(spacing: 16) {
            Picker("Surface", selection: $surface) {
                Text("Solid").tag(StationSheetSurface.solid)
                Text("Glass").tag(StationSheetSurface.glass)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("public.lab.keys.surface")
            Picker("Key state", selection: $state) {
                ForEach(CeremonyLabKeyState.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .sensoryFeedback(PublicHaptics.segment, trigger: state)
            .accessibilityIdentifier("public.lab.keys.state")
            Toggle(isOn: $runsOnPress) {
                Text("Run on press").publicText(PublicType.rowTitle)
                Text("Working, confirmed, then ready").publicText(PublicType.detail)
            }
            .tint(PublicColor.actionGreen)
            .disabled(state != .ready)
            .accessibilityIdentifier("public.lab.keys.run")
            LabeledContent {
                Text(presses, format: .number)
                    .publicText(PublicType.figureRow)
                    .publicRoll(presses)
            } label: {
                Text("Presses").publicText(PublicType.rowTitle)
                Text("Canceled touches don’t count").publicText(PublicType.detail)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Presses")
            .accessibilityValue(Text(presses, format: .number))
            .accessibilityIdentifier("public.lab.keys.presses")
        }
    }
}

private enum CeremonyLabKeyState: CaseIterable {
    case ready, working, confirmed, disabled

    var title: String {
        switch self {
        case .ready: "Ready"
        case .working: "Working"
        case .confirmed: "Confirmed"
        case .disabled: "Disabled"
        }
    }

    var phase: PublicKeyPhase {
        switch self {
        case .ready, .disabled: .ready
        case .working: .working
        case .confirmed: .confirmed
        }
    }
}

private struct CeremonyLabKey: View {
    let kind: PublicKeyKind
    let compact: Bool
    let state: CeremonyLabKeyState
    let runsOnPress: Bool
    let onPress: () -> Void
    /// The timed run a press starts on this key alone. `.ready` means none, and the key shows `state`.
    @State private var run = PublicKeyPhase.ready

    private var shown: CeremonyLabKeyState {
        switch run {
        case .ready: state
        case .working: .working
        case .confirmed: .confirmed
        }
    }

    /// First Signal's sign-in key, or the kit's compact key spelled out, because its short form takes no phase.
    private var style: PublicKeyStyle {
        compact
            ? PublicKeyStyle(kind: kind, height: PublicMetric.keyCompact, label: PublicType.keyLabel, padding: 14,
                             fillsWidth: false, phase: shown.phase)
            : PublicKeyStyle(kind: kind, height: 55, label: PublicTextStyle(17, .bold), phase: shown.phase)
    }

    var body: some View {
        Button(kind == .lit ? "Aluminum" : "Graphite") {
            onPress()
            if runsOnPress { run = .working }
        }
        .buttonStyle(style)
        .disabled(shown != .ready)
        .sensoryFeedback(PublicHaptics.success, trigger: run) { _, now in now == .confirmed }
        .onChange(of: state) { run = .ready }
        .task(id: run) {
            guard run != .ready else { return }
            do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
            run = run == .working ? .confirmed : .ready
        }
        .accessibilityValue(shown.title)
        .accessibilityIdentifier(
            "public.lab.keys.\(kind == .lit ? "aluminum" : "graphite").\(compact ? "compact" : "full")"
        )
    }
}
#endif
#endif
