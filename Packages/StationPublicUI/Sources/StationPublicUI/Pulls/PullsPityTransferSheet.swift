import StationCore
import StationDesignKit
import SwiftUI

nonisolated extension PullsPityTransfer {
    /// Verified channels whose copy would change what Plan uses.
    var offers: [Row] { rows.filter(\.differsFromPlan) }
}

nonisolated extension PullsPityTransfer.Row {
    var differsFromPlan: Bool {
        guard let imported else { return false }
        return switch channel {
        case .exclusive, .wEngine: imported != planned
        // Every S-rank here is featured, so a guarantee carries nothing to copy.
        case .stable, .bangboo: imported.pulls != planned.pulls
        }
    }
}

extension SignalChannel {
    var pityTitle: String { self == .exclusive ? "Agent" : pullsTitle }

    func pityReadout(_ pity: GachaPity) -> String {
        switch self {
        case .exclusive: "\(pity.pulls) · \(pity.guaranteed ? "Guaranteed" : "50/50")"
        case .wEngine: "\(pity.pulls) · \(pity.guaranteed ? "Guaranteed" : "75/25")"
        case .stable, .bangboo: "\(pity.pulls)"
        }
    }
}

struct PullsPityTransferSheet: View {
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss
    @State private var channels: Set<SignalChannel> = []
    @State private var saving = false
    @State private var saveFailed = false

    var body: some View {
        let review = station.inputs.uid.map {
            PullsPityTransfer(uid: $0, archive: station.inputs.archive, standardPool: station.inputs.catalog.standardPool)
        }
        // A finished save empties the offers just before the sheet closes.
        let canCopy = saving || review?.offers.isEmpty == false
        StationDrawer(.heroPeek, spacing: 12, prefersFull: true, dismissDisabled: saving) {
            StationDrawerHeader("Copy pity to Plan") {
                MetalKey(canCopy ? "Cancel" : "Done", compact: true) { dismiss() }
                    .disabled(saving)
            }
            if let review {
                Text(canCopy ? "Choose channels to update."
                     : review.rows.contains { $0.imported != nil } ? "Verified pity already matches Plan."
                     : "No verified pity to copy.")
                    .publicText(PullsStyle.body)
                if let checkedAt = review.checkedAt {
                    let checked = PullsFormat(region: station.inputs.region).timestamp(checkedAt)
                    Text("Imported \(checked) · UID \(PullsImportBoard.maskedUID(review.uid))")
                        .publicText(PullsStyle.detail)
                } else {
                    Text("Import history to review pity.")
                        .publicText(PullsStyle.detail)
                }
                ForEach(review.rows) { row in
                    channelRow(row)
                }
            } else {
                Text("Import history to review pity.")
                    .publicText(PullsStyle.detail)
            }
        } footer: {
            if let review, canCopy {
                VStack(alignment: .leading, spacing: 8) {
                    if saveFailed {
                        Text("Couldn’t update pity. Check values and choose channels again.")
                            .publicText(PullsStyle.detail.colored(PublicColor.amber))
                    }
                    Text(channels.isEmpty ? "Select channels to copy."
                         : "Copy pity and guarantee for \(selectedNames).")
                        .publicText(PullsStyle.detail)
                    Button(saving ? "Updating pity…" : updateTitle) {
                        save(review)
                    }
                    .buttonStyle(PullsStyle.sheetKey(.lit, working: saving))
                    .disabled(channels.isEmpty || saving)
                }
                .padding(.horizontal, PublicMetric.gutter)
                .padding(.vertical, 8)
            }
        }
        .onChange(of: review) { _, _ in
            if !saving { channels.removeAll() }
        }
    }

    private var selectedNames: String {
        SignalChannel.importOrder.filter(channels.contains).map { $0.pityTitle }.formatted(.list(type: .and))
    }

    private var updateTitle: String {
        channels.count == 1 ? "Update \(selectedNames) pity" : "Update pity"
    }

    private func save(_ review: PullsPityTransfer) {
        let selection = channels
        saving = true
        saveFailed = false
        Task {
            let saved = await station.transferPullPity(review, channels: selection)
            if saved {
                dismiss()
            } else {
                saving = false
                channels.removeAll()
                saveFailed = true
            }
        }
    }

    private func channelRow(_ row: PullsPityTransfer.Row) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: Binding(get: { channels.contains(row.channel) }, set: { selected in
                if selected { channels.insert(row.channel) } else { channels.remove(row.channel) }
            })) {
                Text(row.channel.pityTitle).publicText(PullsStyle.rowTitle)
            }
            .tint(PullsStyle.green)
            .disabled(!row.differsFromPlan || saving)

            HStack(alignment: .top, spacing: 10) {
                readout("In Plan", value: row.channel.pityReadout(row.planned))
                readout("In History", value: row.imported.map { row.channel.pityReadout($0) } ?? "Unverified")
            }
            if row.imported == nil {
                Text("Needs a verified streak from your last S-rank. Import a fresh link.")
                    .publicText(PullsStyle.muted)
            } else if !row.differsFromPlan {
                Text("Matches Plan.")
                    .publicText(PullsStyle.muted)
            } else if row.manualIsNewer {
                Text("Plan pity edited since import.")
                    .publicText(PullsStyle.detail.colored(PullsStyle.amber))
            }
        }
        .padding(12)
        .publicSurface(.slab())
    }

    private func readout(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).publicText(PullsStyle.muted)
            Text(value).publicText(PullsStyle.cardTitle)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .publicSurface(.well(radius: 10))
        .accessibilityElement(children: .combine)
    }
}
