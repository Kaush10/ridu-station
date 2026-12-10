#if DEBUG
import StationDesignKit
import SwiftUI

struct OverhangAndPerfLab: View {
    @State private var mode: OverhangLabMode
    @State private var boss: OverhangLabBoss
    private let launch: OverhangLabLaunch
    private let onClose: (() -> Void)?

    init(launch: OverhangLabLaunch = OverhangLabLaunch(), onClose: (() -> Void)? = nil) {
        self.launch = launch
        self.onClose = onClose
        _mode = State(initialValue: launch.mode)
        _boss = State(initialValue: launch.boss)
    }

    var body: some View {
        ZStack(alignment: .top) {
            switch mode {
            case .perf:
                PerfGlassLab(staticPlate: launch.staticPlate, autoScroll: launch.autoScroll)
            case .mid:
                OverhangLabSimulatedMid(boss: boss)
            case .half, .full, .reduceMotion:
                // accessibilityReduceMotion is get-only, so the reduceMotion state is the half under the system setting.
                OverhangLabStage(boss: boss, mode: mode).id("\(mode.rawValue)-\(boss.rawValue)")
            }
            controls
        }
        .preferredColorScheme(.dark)
    }

    private var controls: some View {
        HStack(spacing: 8) {
            Picker("State", selection: $mode) {
                ForEach(OverhangLabMode.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            Button(boss == .pompey ? "Butcher" : "Pompey") { boss = boss == .pompey ? .butcher : .pompey }
            if let onClose { Button("Close", action: onClose) }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}

private struct OverhangLabStage: View {
    let boss: OverhangLabBoss
    let mode: OverhangLabMode
    @State private var overhang = StationOverhang()
    @State private var presented = false
    @State private var heroMaxY: CGFloat?
    @State private var showsHUD = true
    @State private var recorder = OverhangLabRecorder()

    var body: some View {
        let tracked = Binding<StationOverhang>(get: { overhang }, set: { next in
            recorder.record(next, after: overhang)
            overhang = next
        })
        OverhangLabPage(boss: boss)
            .overlay { OverhangArt(boss.art, tint: boss.tint, crop: boss.crop, overhang: overhang) }
            .overlay {
                if showsHUD {
                    OverhangLabReadout(overhang: overhang, heroMaxY: heroMaxY, simulated: false,
                                       telemetryPath: recorder.url.path())
                }
            }
            .overlay(alignment: .bottomLeading) {
                HStack(spacing: 8) {
                    Button(showsHUD ? "Hide HUD" : "Show HUD") { showsHUD.toggle() }
                    Button("Present") { presented = true }
                }
                .buttonStyle(.publicKey(.metal))
                .padding(16)
            }
            .sheet(isPresented: $presented) {
                StationDrawer(.overhang, prefersFull: mode == .full, overhang: tracked) {
                    OverhangLabCard(boss: boss) { maxY in heroMaxY = maxY }
                }
            }
            .onAppear { presented = true }
            .onDisappear { recorder.write() }
    }
}

public extension View {
    /// Covers the app with the overhang and PERF lab when launched with `-overhangLab half|mid|full|reduceMotion|perf`,
    /// optionally `-overhangBoss pompey|butcher`, `-perfPlate glass|static` and `-perfAutoScroll`.
    func overhangLabLaunch(arguments: [String]) -> some View {
        overlay {
            if arguments.contains("-overhangLab") {
                OverhangAndPerfLab(launch: OverhangLabLaunch(arguments: arguments))
            }
        }
    }
}
#endif
