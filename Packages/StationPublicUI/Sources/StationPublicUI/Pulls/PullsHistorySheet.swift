import StationCore
import StationDesignKit
import SwiftUI

struct PullsHistoryPage: View {
    @Binding var channel: SignalChannel
    let sync: () -> Void
    @State private var percentile: PullsHistoryBoard.Percentile?
    @Environment(PublicStation.self) private var station

    var body: some View {
        let board = PullsHistoryBoard(station.inputs, channel: channel, receipt: station.pullSyncReceipt, result: percentile)
        syncCard(board.sync)
            .task(id: board.percentileInput) {
                guard let input = board.percentileInput, percentile?.input != input else { return }
                let result = await PullsHistoryBoard.Percentile.calculate(input)
                if !Task.isCancelled { percentile = result }
            }
        PullsSectionHeader("Luck Telemetry")
        // Paper's History board puts the channel switch at the head of the telemetry slab it filters.
        VStack(alignment: .leading, spacing: 12) {
            StationSegments(title: "Channel", options: SignalChannel.pullsOrder.map { .init(value: $0, title: $0.pullsTitle) },
                            selection: $channel, height: 30)
            if board.isEmpty {
                Text("No \(channel.pullsTitle) pulls in your archive yet.")
                    .publicText(PullsStyle.detail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                PullsLuckCard(board: board)
            }
        }
        .padding(EdgeInsets(top: 14, leading: 16, bottom: 16, trailing: 16))
        .publicSurface(.slab())
        PullsSectionHeader(board.rowsTitle, meta: board.rowsMeta).publicText(PullsStyle.sectionMeta)
            .padding(.top, 16)
        if board.rows.isEmpty {
            Text("S-rank pulls will appear here.")
                .publicText(PullsStyle.detail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .publicSurface(.slab())
        } else {
            PullsSRankList(board: board)
        }
    }

    private func pityTile(_ row: PullsHistoryBoard.Sync.Pity) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(row.channel.pullsTitle).publicText(PullsStyle.caption).fixedSize()
            Text("\(row.pity)").publicText(PullsStyle.statFigure)
            Text(row.detail).publicText(PullsStyle.caption).fixedSize()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(7)
        .publicSurface(.well(radius: 9))
        .accessibilityElement(children: .combine)
    }

    private func syncCard(_ status: PullsHistoryBoard.Sync) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("History & Sync").publicText(PullsStyle.sectionTitle)
                .accessibilityAddTraits(.isHeader)
            Text(status.timestamp).publicText(PullsStyle.detail)
            // Four across while the words fit whole, then two by two, then one column.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 6) { ForEach(status.pity, id: \.channel, content: pityTile) }
                Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                    ForEach(Array(stride(from: 0, to: status.pity.count, by: 2)), id: \.self) { start in
                        GridRow {
                            ForEach(status.pity[start..<min(start + 2, status.pity.count)], id: \.channel, content: pityTile)
                        }
                    }
                }
                VStack(spacing: 6) { ForEach(status.pity, id: \.channel, content: pityTile) }
            }
            if let confirmation = status.confirmation {
                Label(confirmation, systemImage: "checkmark.circle")
                    .publicText(PullsStyle.detail)
                    .accessibilityIdentifier("pulls-sync-saved")
            }
            Button("Sync Signal Search", systemImage: "arrow.trianglehead.clockwise", action: sync)
                .buttonStyle(PullsStyle.sheetKey(.lit))
        }
        .padding(14)
        .publicSurface(.slab())
    }
}

private struct PullsLuckCard: View {
    let board: PullsHistoryBoard

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(board.stats, id: \.self) { stat in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(stat.title).publicText(PullsStyle.muted)
                        PublicFigure(stat.figure, unit: stat.unit, style: PullsStyle.bigStat,
                                     unitStyle: PullsStyle.percentUnit, color: PullsStyle.color(stat.tone))
                        Text(stat.detail).publicText(PullsStyle.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .publicSurface(.well(radius: 14))
                    .accessibilityElement(children: .combine)
                }
            }
            if let percentile = board.percentile {
                VStack(spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Luck percentile").publicText(PullsStyle.cardTitle)
                        Spacer(minLength: 8)
                        let ordinal = PullsFormat.ordinal(percentile)
                        PublicFigure(ordinal.number, unit: ordinal.suffix, style: PullsStyle.percent,
                                     unitStyle: PullsStyle.percentUnit)
                    }
                    PullsPercentileBar(fraction: Double(percentile) / 100)
                    HStack {
                        Text("Unluckier")
                        Spacer()
                        Text("Median")
                        Spacer()
                        Text("Luckier")
                    }
                    .publicText(PullsStyle.caption)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Luck percentile")
                .accessibilityValue(PullsFormat.ordinal(percentile).number + PullsFormat.ordinal(percentile).suffix)
            }
            if let narrative = board.narrative {
                Text(narrative).publicText(PullsStyle.detail).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct PullsPercentileBar: View {
    let fraction: Double

    var body: some View {
        Canvas { context, size in
            let track = CGRect(x: 0, y: (size.height - 6) / 2, width: size.width, height: 6)
            PublicDraw.surface(&context, in: track, shape: .rounded(3), paints: [.solid(PullsStyle.well)],
                               shadows: [.inset(0, 1, 2, 0, 0x000000BF)])
            PublicDraw.surface(&context, in: CGRect(x: 0, y: track.minY, width: size.width * fraction, height: 6),
                               shape: .rounded(3), paints: [PullsMeter.paint(.text)])
            context.fill(Path(CGRect(x: size.width / 2 - 0.5, y: 0, width: 1, height: size.height)),
                         with: .color(PublicColor.muted))
            var glow = context
            glow.addFilter(.shadow(color: .white.opacity(0.6), radius: 4))
            glow.fill(Path(roundedRect: CGRect(x: size.width * fraction - 1, y: 0, width: 2, height: size.height),
                           cornerRadius: 1), with: .color(.white))
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }
}

private struct PullsSRankList: View {
    let board: PullsHistoryBoard

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(board.rows.enumerated()), id: \.element.id) { index, row in
                if row.firstBeyondHoYo {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "archivebox")
                            .fixedPublicFont(.symbol(13, .medium))
                            .foregroundStyle(PublicColor.muted)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Beyond HoYo’s 6-month window")
                                .publicText(PullsStyle.detail.colored(PublicColor.text))
                            Text("Before \(board.keptSince) · kept in your archive").publicText(PullsStyle.muted)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 12)
                    .padding(.horizontal, 12)
                    .publicSurface(.well(radius: 12))
                    .padding(.vertical, 6)
                    .accessibilityElement(children: .combine)
                } else if index > 0 {
                    PullsHairline()
                }
                PullsSRankRow(row: row)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .background {
            PublicSlabBacking(cornerRadius: PublicRadius.slab)
                .transition(.identity)
        }
    }
}

private struct PullsSRankRow: View {
    let row: PullsHistoryBoard.Row

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(row.date).publicText(PullsStyle.date)
                Text(row.year).publicText(PullsStyle.year)
            }
            .frame(width: 52, alignment: .leading)
            AgentsPortrait(name: row.name, art: row.art, attribute: row.attribute, radius: 10, monogram: 13)
                .frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.name).publicText(PullsStyle.cardTitle).lineLimit(1)
                Text(row.outcome).publicText(PullsStyle.muted)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                PublicFigure("\(row.pity)", style: PullsStyle.pityFigure)
                PullsMeter(fraction: row.fraction, tone: row.tone, height: 5).frame(width: 52)
            }
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.name), \(row.date.capitalized) \(row.year)")
        .accessibilityValue("\(row.outcome), pity \(row.pity)")
    }
}
