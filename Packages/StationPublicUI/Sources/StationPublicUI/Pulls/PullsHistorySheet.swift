import StationCore
import StationDesignKit
import SwiftUI

struct PullsHistoryPage: View {
    @Binding var channel: SignalChannel
    let bangboo: PullsBoard.Bangboo
    let sync: () -> Void
    @State private var percentile: PullsHistoryBoard.Percentile?
    @Environment(PublicStation.self) private var station

    var body: some View {
        let board = PullsHistoryBoard(station.inputs, channel: channel, receipt: station.pullSyncReceipt, result: percentile)
        VStack(alignment: .leading, spacing: 24) {
            syncCard(board)
            if channel == .bangboo && (bangboo.boopons > 0 || bangboo.pity > 0) {
                PullsBangbooBay(bangboo: bangboo)
            }
            VStack(alignment: .leading, spacing: 12) {
                PullsSectionHeader("Luck Telemetry", meta: "vs. the odds").publicText(PullsStyle.sectionMeta)
                telemetry(board)
            }
            VStack(alignment: .leading, spacing: 12) {
                PullsSectionHeader(board.rowsTitle, meta: "\(channel.pullsTitle) · pity at drop")
                    .publicText(PullsStyle.sectionMeta)
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(board.rowsMeta)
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
        }
        .task(id: board.percentileInput) {
            guard let input = board.percentileInput, percentile?.input != input else { return }
            let result = await PullsHistoryBoard.Percentile.calculate(input)
            if !Task.isCancelled { percentile = result }
        }
    }

    private func telemetry(_ board: PullsHistoryBoard) -> some View {
        // Paper's History board puts the channel switch at the head of the telemetry slab it filters.
        VStack(alignment: .leading, spacing: 12) {
            StationSegments(title: "Channel", options: SignalChannel.pullsOrder.map { .init(value: $0, title: $0.pullsTitle) },
                            selection: $channel, style: .channel)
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
    }

    private func pityTile(_ row: PullsHistoryBoard.Sync.Pity) -> some View {
        VStack(spacing: 3) {
            PullsTabular(row.channel.pullsTitle.uppercased(), size: 9, tracking: 0.08).pullsLineBox(11)
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text("\(row.pity)").publicText(PullsStyle.statFigure)
                Text("/\(row.hardPity)").publicText(PullsStyle.statUnit)
            }
            .fixedSize()
            .pullsLineBox(20)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func syncCard(_ board: PullsHistoryBoard) -> some View {
        let status = board.sync
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                PullsDot(color: status.lastSync == nil ? PublicColor.unlit : PullsStyle.green, size: 9)
                    .frame(width: 18, height: 18)
                    .publicSurface(.well(radius: 9))
                VStack(alignment: .leading, spacing: 2) {
                    Text(status.timestamp).publicText(PullsStyle.menuLabel).accessibilityAddTraits(.isHeader)
                    Text(board.subtitle).publicText(PullsStyle.scopeNote)
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    ForEach(status.pity, id: \.channel) { row in
                        if row.channel != status.pity.first?.channel {
                            PullsStyle.modeTile.frame(width: 1, height: 34)
                        }
                        pityTile(row)
                    }
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())]) {
                    ForEach(status.pity, id: \.channel, content: pityTile)
                }
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 4)
            .publicSurface(.well(radius: 14))
            if let confirmation = status.confirmation {
                Label(confirmation, systemImage: "checkmark.circle")
                    .publicText(PullsStyle.detail)
                    .accessibilityIdentifier("pulls-sync-saved")
            }
            Button("Sync Signal Search", systemImage: "arrow.triangle.2.circlepath", action: sync)
                .buttonStyle(EventsKeyStyle(height: 46, label: EventsStyle.bigKey))
        }
        .padding(16)
        .publicSurface(.slab())
    }
}

private struct PullsLuckCard: View {
    let board: PullsHistoryBoard

    var body: some View {
        if let percentile = board.percentile {
            let ordinal = PullsFormat.ordinal(percentile)
            VStack(spacing: 8) {
                HStack(alignment: .lastTextBaseline) {
                    Text("Top \(max(1, 100 - percentile))%").publicText(PullsStyle.percentile)
                    Spacer(minLength: 6)
                    Text("\(ordinal.number)\(ordinal.suffix) percentile")
                        .publicText(PullsStyle.detail).multilineTextAlignment(.trailing)
                }
                VStack(spacing: 0) {
                    PullsPercentileBar(fraction: Double(percentile) / 100)
                    HStack {
                        Text("UNLUCKY")
                        Spacer()
                        Text("MEDIAN")
                        Spacer()
                        Text("LUCKY")
                    }
                    .publicText(PullsStyle.gaugeLabel)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Luck percentile")
            .accessibilityValue(ordinal.number + ordinal.suffix)
        }
        HStack(alignment: .top, spacing: 10) {
            ForEach(board.stats, id: \.self) { stat in
                VStack(alignment: .leading, spacing: 3) {
                    Text(stat.title.uppercased()).publicText(PullsStyle.gaugeLabel.colored(PullsStyle.scopeLabel))
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(stat.figure).publicText(PullsStyle.bigStat)
                        if let unit = stat.unit { Text(unit).publicText(PullsStyle.bigStatUnit) }
                    }
                    Text(stat.detail).publicText(PullsStyle.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .publicSurface(.well(radius: 14))
                .accessibilityElement(children: .combine)
            }
        }
        if let narrative = board.narrative {
            Text(narrative).publicText(PullsStyle.narrative)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 11)
                .overlay(alignment: .top) { PullsStyle.rule.frame(height: 1) }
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
            let x = min(max(6, size.width * fraction), size.width - 6)
            let marker = CGRect(x: x - 6, y: 1, width: 12, height: 12)
            context.fill(Path(ellipseIn: marker.insetBy(dx: -2, dy: -2)), with: .color(PullsStyle.scopeEdge))
            glow.fill(Path(ellipseIn: marker), with: .color(PullsStyle.scopeInk))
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
                            Text("Saved beyond HoYo's 6-month window")
                                .publicText(PullsStyle.detail.colored(PublicColor.text))
                            Text("Older than \(board.keptSince) · kept only in your archive").publicText(PullsStyle.muted)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 12)
                    .accessibilityElement(children: .combine)
                } else if index > 0 {
                    PullsHairline()
                }
                PullsSRankRow(row: row)
            }
        }
        .padding(EdgeInsets(top: 4, leading: 16, bottom: 6, trailing: 16))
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
            .frame(width: 50, alignment: .leading)
            AgentsPortrait(name: row.name, art: row.art, attribute: row.attribute, radius: 10, monogram: 13)
                .frame(width: 40, height: 40)
                .overlay(alignment: .bottom) { PullsStyle.amber.frame(height: 3) }
                .clipShape(.rect(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 1) {
                Text(row.name).publicText(PullsStyle.cardTitle).publicLineLimit()
                Text(row.outcome.uppercased()).publicText(PullsStyle.outcome(row.result))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(PullsStyle.outcome(row.result).color.opacity(0.12), in: .rect(cornerRadius: 5))
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                PublicFigure("\(row.pity)", style: PullsStyle.pityFigure)
                PullsMeter(fraction: row.fraction, tone: row.tone, height: 4).frame(width: 64)
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.name), \(row.date.capitalized) \(row.year)")
        .accessibilityValue("\(row.outcome), pity \(row.pity)")
    }
}
