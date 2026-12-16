import StationCore
import StationDesignKit
import SwiftUI

/// One channel's pity as the sheet opened it, with the Proxy it belongs to.
struct PullsPityDraft {
    let dial: PullsBoard.Dial
    private let uid: GameUID?
    var count: String
    var guaranteed: Bool

    init(_ inputs: PublicInputs, channel: SignalChannel) {
        dial = PullsBoard.Dial(PullsContext(inputs, engine: GachaProbabilityEngine()), channel: channel)
        uid = inputs.uid
        count = String(dial.pity)
        guaranteed = dial.guaranteed
    }

    var value: Int? {
        guard let parsed = Int(count), dial.range.contains(parsed) else { return nil }
        return parsed
    }

    /// Saves only over the pity this draft opened with. An archive that opens late or another save can replace it.
    func save(to station: PublicStation) async -> Bool {
        guard let value else { return false }
        let pity = GachaPity(pulls: value, guaranteed: guaranteed)
        let original = GachaPity(pulls: dial.pity, guaranteed: dial.guaranteed)
        let channel = dial.channel
        let owner = uid
        let now = station.now()
        return await station.write { (archive: inout PublicArchive) throws(PublicArchiveError) in
            guard archive.profiles.selectedUID == owner else { throw .pullAccountChanged }
            try archive.plans.update(for: owner) { (planner: inout PullPlanner) throws(PublicArchiveError) in
                guard planner.pity(on: channel) == original else { throw .pullPityReviewChanged }
                planner.setPity(pity, on: channel, at: now)
            }
        }
    }
}

struct PullsPitySheet: View {
    let dial: PullsBoard.Dial
    @Environment(PublicStation.self) private var station

    var body: some View {
        // The tapped dial can be older than the saved pity, so the draft reads its own.
        PullsPityEditor(PullsPityDraft(station.inputs, channel: dial.channel))
    }
}

private struct PullsPityEditor: View {
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss
    @State private var draft: PullsPityDraft
    private var save = PullsSave()

    init(_ draft: PullsPityDraft) {
        _draft = State(initialValue: draft)
    }

    var body: some View {
        let dial = draft.dial
        let value = draft.value
        StationDrawer(.fitted, dismissDisabled: save.running) {
            StationDrawerHeader("\(dial.title) pity") {
                Button("Cancel", role: .cancel) { dismiss() }.buttonStyle(.publicKey(.metal, compact: true))
            }
            VStack(spacing: 4) {
                Text("SINCE LAST S-RANK").publicText(PullsStyle.kicker)
                HStack {
                    PullsStepKey(symbol: "minus", label: "Decrease pity", enabled: (value ?? 0) > 0, size: 44) {
                        draft.count = String((value ?? 1) - 1)
                    }
                    TextField("Pity", text: $draft.count)
                        .publicText(PullsStyle.dialFigure)
                        .multilineTextAlignment(.center)
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                    PullsStepKey(symbol: "plus", label: "Increase pity",
                                 enabled: (value ?? dial.hardPity) < dial.range.upperBound, size: 44) {
                        draft.count = String((value ?? 0) + 1)
                    }
                }
                Text(value.map { "\(dial.hardPity - $0) to hard pity" } ?? "Enter 0–\(dial.range.upperBound)")
                    .publicText(PullsStyle.detail, color: value == nil ? PublicColor.amber : PublicColor.detail)
            }
            .padding(16)
            .publicSurface(.well())
            Text("Next S-rank").publicText(PullsStyle.rowTitle)
            Picker("Next S-rank", selection: $draft.guaranteed) {
                Text(dial.odds).tag(false)
                Text("Guaranteed").tag(true)
            }
            .pickerStyle(.segmented)
            .sensoryFeedback(PublicHaptics.segment, trigger: draft.guaranteed)
            HStack {
                Text("Source")
                Spacer()
                Text(dial.source).foregroundStyle(PublicColor.detail)
            }
            .publicText(PullsStyle.body)
        } footer: {
            Button("Save pity") {
                save.run { await draft.save(to: station) } then: { dismiss() }
            }
            .buttonStyle(PullsStyle.sheetKey(.lit, working: save.running))
            .disabled(value == nil)
        }
        .disabled(save.running)
        .interactiveDismissDisabled(save.running)
        .alert("Couldn’t save changes", isPresented: save.$failed) {
            Button("OK", role: .cancel) {}
        } message: {
            if case .rejected? = station.writeError {
                Text("Your saved pity changed. Cancel and open this again.")
            } else {
                Text("Check your archive in Settings and try again.")
            }
        }
        .sensoryFeedback(PublicHaptics.failure, trigger: save.failed) { _, failed in failed }
    }
}
