import StationCore
import StationDesignKit
import SwiftUI

struct EndgameTeamsSheet: View {
    @State var mode: EndgameMode
    @Environment(PublicStation.self) private var station

    var body: some View {
        let inputs = station.inputs
        let format = EndgameFormat(region: inputs.region)
        let usage = EndgameTeamUsage(inputs, mode: mode)
        StationDrawer(.workspace) {
            StationDrawerHeader("Team usage", subtitle: usage.columns.count == 1 ? "Last cycle" : "Last \(usage.columns.count) cycles")
            Picker("Mode", selection: $mode) {
                Text(EndgameMode.assault.title).tag(EndgameMode.assault)
                Text(EndgameMode.shiyu.title).tag(EndgameMode.shiyu)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .sensoryFeedback(PublicHaptics.segment, trigger: mode)
            EndgameUsageGrid(usage: usage, format: format)
            if !usage.rematches.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    EndgameSectionHeader("Rematches") {
                        Text("Same team, same boss").publicText(EndgameStyle.sectionMeta)
                    }
                    ForEach(usage.rematches) { rematch in
                        EndgameRematchCard(rematch: rematch, columns: usage.columns.count, format: format)
                    }
                }
                .padding(.top, 14)
            }
        }
    }
}

private struct EndgameUsageGrid: View {
    let usage: EndgameTeamUsage
    let format: EndgameFormat

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 7) {
                HStack(alignment: .bottom, spacing: 10) {
                    Color.clear.frame(width: 28, height: 1)
                    HStack(spacing: 4) {
                        ForEach(usage.columns) { column in
                            let date = format.dayCaps(column.opens)
                            VStack(spacing: 0) {
                                Text(date.month).publicText(EndgameStyle.gridDate, color: column.isOpen ? EndgameStyle.silver : nil)
                                Text(date.day).publicText(EndgameStyle.gridDay, color: column.isOpen ? EndgameStyle.silver : nil)
                            }
                            .frame(width: 24)
                        }
                    }
                    Spacer(minLength: 0)
                }
                ForEach(usage.rows) { row in
                    HStack(spacing: 10) {
                        EndgameFaceChip(face: row.face, size: 28, radius: 8)
                        HStack(spacing: 4) {
                            ForEach(Array(row.ran.enumerated()), id: \.offset) { index, ran in
                                EndgameUsageCell(ran: ran, isOpen: usage.columns[index].isOpen)
                            }
                        }
                        Text("\(row.count)/\(row.ran.count)")
                            .publicText(EndgameStyle.detailFigure.colored(row.count * 2 <= row.ran.count ? PublicColor.detail : PublicColor.text))
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(row.face.name)
                    .accessibilityValue("Ran \(row.count) of \(row.ran.count) cycles")
                }
                if usage.rows.isEmpty {
                    Text("No teams kept for this mode yet").publicText(EndgameStyle.detail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14))
            .publicSurface(.well(radius: 16))
            HStack(spacing: 14) {
                legend("Ran", ran: true)
                legend("Sat out", ran: false)
                Spacer(minLength: 8)
                Text("Saved on this phone").publicText(EndgameStyle.muted)
            }
            .padding(.horizontal, 4)
        }
        .padding(14)
        .publicSurface(.slab())
    }

    private func legend(_ title: String, ran: Bool) -> some View {
        HStack(spacing: 6) {
            EndgameUsageCell(ran: ran, isOpen: false, size: CGSize(width: 12, height: 10))
            Text(title).publicText(EndgameStyle.muted)
        }
    }
}

private struct EndgameUsageCell: View {
    let ran: Bool
    let isOpen: Bool
    var size = CGSize(width: 24, height: 18)

    var body: some View {
        let radius = size.height < 12 ? 3.0 : 5.0
        Group {
            if ran {
                PublicSurface(shape: .rounded(radius), paints: [.solid(isOpen ? EndgameStyle.fresh : PublicColor.lampGreen)],
                              shadows: [.inset(0, 1, 0, 0, 0xFFFFFF59), .inset(0, -5, 6, 0, 0x0000002E)]
                                  + (isOpen ? [.outer(0, 0, 6, 0, 0x5CF27A66)] : []))
            } else {
                PublicSurface(shape: .rounded(radius), paints: [.solid(PublicColor.lampOff)], shadows: [.inset(0, 0, 0, 1, 0xFFFFFF0D)])
            }
        }
        .frame(width: size.width, height: size.height)
    }
}

private struct EndgameRematchCard: View {
    let rematch: EndgameTeamUsage.Rematch
    let columns: Int
    let format: EndgameFormat

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                EndgameLineupFaces(lineup: rematch.lineup)
                VStack(alignment: .trailing, spacing: 0) {
                    PublicFigure(EndgameFormat.number(rematch.score), style: EndgameStyle.sideFigure)
                    if let change = rematch.change {
                        Text(EndgameFormat.signed(change))
                            .publicText(EndgameStyle.smallDelta, color: change < 0 ? PublicColor.down : PublicColor.up)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            EndgameSparkline(fights: rematch.fights, columns: columns)
                .frame(height: 30)
                .padding(EdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 10))
                .publicSurface(.well(radius: 12))
            HStack {
                Text("\(rematch.shortName) · \(rematch.fights.count) fights since \(format.day(rematch.fights[0].opens))")
                    .publicText(EndgameStyle.muted).lineLimit(1)
                Spacer(minLength: 8)
                if let previous = rematch.previous {
                    Text("vs \(format.day(previous.opens))").publicText(EndgameStyle.muted)
                }
            }
        }
        .padding(14)
        .publicSurface(.slab())
        .accessibilityElement(children: .combine)
    }
}

private struct EndgameSparkline: View {
    let fights: [EndgameTeamUsage.Fight]
    let columns: Int

    var body: some View {
        let fights = fights, columns = columns
        Canvas { context, size in
            let scores = fights.map(\.score)
            let low = scores.min() ?? 0, high = scores.max() ?? 0
            let points = fights.map { fight in
                CGPoint(x: 4 + (size.width - 8) * CGFloat(fight.column) / CGFloat(max(1, columns - 1)),
                        y: high > low ? 4 + (size.height - 8) * (1 - CGFloat(fight.score - low) / CGFloat(high - low)) : size.height / 2)
            }
            guard let last = points.last else { return }
            var line = Path()
            line.addLines(points)
            context.stroke(line, with: .color(EndgameStyle.silverDeep), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            for point in points.dropLast() {
                context.fill(Path(ellipseIn: CGRect(x: point.x - 2, y: point.y - 2, width: 4, height: 4)), with: .color(EndgameStyle.silver))
            }
            let up = fights.count < 2 || fights[fights.count - 1].score >= fights[fights.count - 2].score
            let color = up ? EndgameStyle.fresh : PublicColor.down
            context.fill(Path(ellipseIn: CGRect(x: last.x - 6, y: last.y - 6, width: 12, height: 12)), with: .color(color.opacity(0.2)))
            context.fill(Path(ellipseIn: CGRect(x: last.x - 3.5, y: last.y - 3.5, width: 7, height: 7)), with: .color(color))
        }
        .accessibilityHidden(true)
    }
}
