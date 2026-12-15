import StationCore
import StationDesignKit
import SwiftUI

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
        StationDrawer(.heroPeek, spacing: 12, prefersFull: true, dismissDisabled: saving) {
            StationDrawerHeader("Copy pity to Plan") {
                MetalKey("Cancel", compact: true) { dismiss() }
                    .disabled(saving)
            }
            if let review {
                Text("Choose which channels to update.").publicText(PullsStyle.body)
                if let checkedAt = review.checkedAt {
                    let checked = PullsFormat(region: station.inputs.region).timestamp(checkedAt)
                    Text("Imported \(checked) · UID \(PullsImportBoard.maskedUID(review.uid))")
                        .publicText(PullsStyle.detail)
                } else {
                    Text("Import Signal Search history to review pity.")
                        .publicText(PullsStyle.detail)
                }
                ForEach(review.rows) { row in
                    channelRow(row)
                }
            } else {
                Text("Import Signal Search history to review pity.")
                    .publicText(PullsStyle.detail)
            }
        } footer: {
            if let review {
                VStack(alignment: .leading, spacing: 8) {
                    if saveFailed {
                        Text("Couldn’t update pity. Review the current values and choose channels again.")
                            .publicText(PullsStyle.detail.colored(PublicColor.amber))
                    }
                    Text(channels.isEmpty ? "Choose the channels whose pity you want to copy."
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
        .onChange(of: review) { _, _ in channels.removeAll() }
    }

    private var selectedNames: String {
        SignalChannel.importOrder.filter(channels.contains).map(Self.title).formatted(.list(type: .and))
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
            saving = false
            if saved {
                dismiss()
            } else {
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
                Text(Self.title(row.channel)).publicText(PullsStyle.rowTitle)
            }
            .tint(PullsStyle.green)
            .disabled(row.imported == nil || saving)

            HStack(alignment: .top, spacing: 10) {
                readout("In Plan", value: Self.value(row.planned, on: row.channel))
                readout("In History", value: row.imported.map { Self.value($0, on: row.channel) } ?? "Unverified")
            }
            if row.imported == nil {
                Text("Copy requires a verified streak from the last S-rank. Import a fresh link to check.")
                    .publicText(PullsStyle.muted)
            } else if row.manualIsNewer {
                Text("You edited Plan pity after this import.")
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

    private static func title(_ channel: SignalChannel) -> String {
        channel == .exclusive ? "Agent" : channel.pullsTitle
    }

    private static func value(_ pity: GachaPity, on channel: SignalChannel) -> String {
        switch channel {
        case .exclusive: "\(pity.pulls) · \(pity.guaranteed ? "Guaranteed" : "50/50")"
        case .wEngine: "\(pity.pulls) · \(pity.guaranteed ? "Guaranteed" : "75/25")"
        case .stable, .bangboo: "\(pity.pulls)"
        }
    }
}
