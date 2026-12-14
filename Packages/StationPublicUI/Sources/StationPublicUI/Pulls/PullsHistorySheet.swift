import StationCore
import StationDesignKit
import SwiftUI

struct PullsHistoryPage: View {
    @Binding var channel: SignalChannel
    let sync: () -> Void
    @State private var picks = 0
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
        Picker("Channel", selection: Binding(get: { channel }, set: { selection in
            guard selection != channel else { return }
            channel = selection
            picks += 1
        })) {
            ForEach(SignalChannel.pullsOrder, id: \.self) { channel in
                Text(channel.pullsTitle).tag(channel)
            }
        }
        .pickerStyle(.segmented)
        .sensoryFeedback(PublicHaptics.segment, trigger: picks)
        .padding(.vertical, 12)
        PullsSectionHeader("Luck Telemetry")
        if board.isEmpty {
            Text("No \(channel.pullsTitle) pulls in your archive yet.")
                .publicText(PullsStyle.detail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .publicSurface(.slab())
        } else {
            PullsLuckCard(board: board)
        }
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

    private func syncCard(_ status: PullsHistoryBoard.Sync) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("History & Sync").publicText(PullsStyle.sectionTitle)
                .accessibilityAddTraits(.isHeader)
            Text(status.timestamp).publicText(PullsStyle.detail)
            HStack(alignment: .top, spacing: 6) {
                ForEach(status.pity, id: \.channel) { row in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(row.channel.pullsTitle).publicText(PullsStyle.caption).lineLimit(1).minimumScaleFactor(0.7)
                        Text("\(row.pity)").publicText(PullsStyle.statFigure)
                        Text(row.detail).publicText(PullsStyle.caption).lineLimit(1).minimumScaleFactor(0.65)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(7)
                    .publicSurface(.well(radius: 9))
                    .accessibilityElement(children: .combine)
                }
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
            } else if board.percentileInput != nil {
                VStack(spacing: 8) {
                    HStack {
                        Text("Luck percentile").publicText(PullsStyle.cardTitle)
                        Spacer()
                        PublicLoadingLine(width: 62, height: 20)
                    }
                    PublicLoadingLine(height: 6)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Calculating luck percentile")
            }
            if let narrative = board.narrative {
                Text(narrative).publicText(PullsStyle.detail).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .publicSurface(.slab())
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
