import StationCore
import StationDesignKit
import SwiftUI

struct PullsPitySheet: View {
    let dial: PullsBoard.Dial
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss
    @State private var count: String
    @State private var guaranteed: Bool
    private var save = PullsSave()

    init(dial: PullsBoard.Dial) {
        self.dial = dial
        _count = State(initialValue: String(dial.pity))
        _guaranteed = State(initialValue: dial.guaranteed)
    }

    private var value: Int? {
        guard let parsed = Int(count), dial.range.contains(parsed) else { return nil }
        return parsed
    }

    var body: some View {
        StationDrawer(.fitted, dismissDisabled: save.running) {
            StationDrawerHeader("\(dial.title) pity") {
                Button("Cancel", role: .cancel) { dismiss() }.buttonStyle(.publicKey(.metal, compact: true))
            }
            VStack(spacing: 4) {
                Text("SINCE LAST S-RANK").publicText(PullsStyle.kicker)
                HStack {
                    PullsStepKey(symbol: "minus", label: "Decrease pity", enabled: (value ?? 0) > 0, size: 44) {
                        count = String((value ?? 1) - 1)
                    }
                    TextField("Pity", text: $count)
                        .publicText(PullsStyle.dialFigure)
                        .multilineTextAlignment(.center)
                        #if os(iOS)
                        .keyboardType(.numberPad)
                        #endif
                    PullsStepKey(symbol: "plus", label: "Increase pity",
                                 enabled: (value ?? dial.hardPity) < dial.range.upperBound, size: 44) {
                        count = String((value ?? 0) + 1)
                    }
                }
                Text(value.map { "\(dial.hardPity - $0) to hard pity" } ?? "Enter 0–\(dial.range.upperBound)")
                    .publicText(PullsStyle.detail, color: value == nil ? PublicColor.amber : PublicColor.detail)
            }
            .padding(16)
            .publicSurface(.well())
            Text("Next S-rank").publicText(PullsStyle.rowTitle)
            Picker("Next S-rank", selection: $guaranteed) {
                Text(dial.odds).tag(false)
                Text("Guaranteed").tag(true)
            }
            .pickerStyle(.segmented)
            .sensoryFeedback(PublicHaptics.segment, trigger: guaranteed)
            HStack {
                Text("Source")
                Spacer()
                Text(dial.source).foregroundStyle(PublicColor.detail)
            }
            .publicText(PullsStyle.body)
        } footer: {
            Button("Save pity") {
                guard let value else { return }
                let pity = GachaPity(pulls: value, guaranteed: guaranteed)
                let channel = dial.channel
                save.run {
                    await station.updatePlanner { planner, now in planner.setPity(pity, on: channel, at: now) }
                } then: { dismiss() }
            }
            .buttonStyle(PullsStyle.sheetKey(.lit, working: save.running))
            .disabled(value == nil)
        }
        .pullsSaveFeedback(save)
    }
}
