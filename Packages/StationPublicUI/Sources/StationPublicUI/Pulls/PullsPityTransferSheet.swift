import StationCore
import StationDesignKit
import SwiftUI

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
    /// The review being saved stays on screen until the sheet closes, so copied rows don't regroup on the way out.
    @State private var submitted: PullsPityTransfer?
    @State private var saveFailed = false

    private var saving: Bool { submitted != nil }

    var body: some View {
        let live = station.inputs.uid.map {
            PullsPityTransfer(uid: $0, archive: station.inputs.archive, standardPool: station.inputs.catalog.standardPool)
        }
        let review = submitted ?? live
        let offers = review?.offers ?? []
        StationDrawer(.heroPeek, spacing: 12, prefersFull: true, dismissDisabled: saving) {
            StationDrawerHeader("Copy pity to Plan") {
                MetalKey(offers.isEmpty ? "Done" : "Cancel", compact: true) { dismiss() }
                    .disabled(saving)
            }
            if let review, let checkedAt = review.checkedAt {
                let checked = PullsFormat(region: station.inputs.region).timestamp(checkedAt)
                Text("Imported \(checked) · UID \(PullsImportBoard.maskedUID(review.uid))")
                    .publicText(PullsStyle.detail)
                ForEach(offers) { offerCard($0) }
                let matches = review.rows.filter { $0.imported != nil && !$0.differsFromPlan }
                if !matches.isEmpty {
                    quietGroup("Matches Plan", rows: matches)
                }
                let unverified = review.rows.filter { $0.imported == nil }
                if !unverified.isEmpty {
                    quietGroup("Unverified", column: "In Plan", rows: unverified)
                    Text("Import a fresh link to verify pity since your last S-rank.")
                        .publicText(PullsStyle.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("Import history to review pity.")
                    .publicText(PullsStyle.detail)
            }
        } footer: {
            if let review, !offers.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    if saveFailed {
                        Text("Couldn’t update pity. Check values and choose channels again.")
                            .publicText(PullsStyle.detail.colored(PublicColor.amber))
                    }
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
        .onChange(of: live) { _, _ in
            if !saving { channels.removeAll() }
        }
    }

    private var updateTitle: String {
        guard channels.count == 1, let channel = channels.first else { return "Update pity" }
        return "Update \(channel.pityTitle) pity"
    }

    private func save(_ review: PullsPityTransfer) {
        let selection = channels
        submitted = review
        saveFailed = false
        Task {
            let saved = await station.transferPullPity(review, channels: selection)
            if saved {
                dismiss()
            } else {
                submitted = nil
                channels.removeAll()
                saveFailed = true
            }
        }
    }

    private func offerCard(_ row: PullsPityTransfer.Row) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: Binding(get: { channels.contains(row.channel) }, set: { selected in
                if selected { channels.insert(row.channel) } else { channels.remove(row.channel) }
            })) {
                Text(row.channel.pityTitle).publicText(PullsStyle.rowTitle)
            }
            .tint(PullsStyle.green)
            .disabled(saving)

            HStack(alignment: .top, spacing: 10) {
                readout("In Plan", value: row.channel.pityReadout(row.planned))
                if let imported = row.imported {
                    readout("In History", value: row.channel.pityReadout(imported))
                }
            }
            if row.manualIsNewer {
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

    /// Channels with nothing to choose, one Plan value each. The shared grid lines the values up.
    private func quietGroup(_ title: String, column: String? = nil, rows: [PullsPityTransfer.Row]) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 0) {
            GridRow {
                Text(title)
                    .publicText(PullsStyle.cardTitle)
                    .accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                if let column {
                    Text(column).publicText(PullsStyle.muted).accessibilityHidden(true)
                }
            }
            ForEach(rows) { row in
                let value = row.channel.pityReadout(row.planned)
                PullsHairline()
                GridRow {
                    Text(row.channel.pityTitle)
                        .publicText(PullsStyle.detail)
                        .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                        .accessibilityHidden(true)
                    Text(value)
                        .publicText(PullsStyle.detail.colored(PublicColor.text))
                        .accessibilityLabel([row.channel.pityTitle, column, value].compactMap { $0 }
                            .joined(separator: ", "))
                }
            }
        }
        .padding(.horizontal, 12)
        .publicSurface(.well(radius: 12))
    }
}
