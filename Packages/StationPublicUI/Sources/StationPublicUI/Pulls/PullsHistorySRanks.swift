import StationCore
import StationDesignKit
import SwiftUI

/// Every S-rank on a channel against the model average, and how the channel's luck compares.
struct PullsSRanksPage: View {
    let channel: SignalChannel
    @State private var percentile: PullsHistoryBoard.Percentile?
    @Environment(PublicStation.self) private var station

    var body: some View {
        let board = PullsHistoryBoard(station.inputs, channel: channel, result: percentile)
        PullsHistoryScreen(title: "S-ranks",
                           subtitle: "\(channel.pullsTitle) · \(PullsFormat.number(board.totalPulls)) pulls") {
            summary(board).padding(.bottom, 16)
            timeline(board).padding(.bottom, 20)
            if let record = board.record, !board.sRanks.isEmpty { won(record).padding(.bottom, 20) }
            if let input = board.percentileInput { luck(board, input: input) }
        }
        .task(id: board.percentileInput) {
            guard let input = board.percentileInput, percentile?.input != input else { return }
            let result = await PullsHistoryBoard.Percentile.calculate(input)
            if !Task.isCancelled { percentile = result }
        }
    }

    private func summary(_ board: PullsHistoryBoard) -> some View {
        PullsHistoryHousing {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Pulls per S-rank").publicText(PullsHistoryStyle.screenTitle)
                    PublicFigure(board.average.map { PullsFormat.decimal($0) } ?? "—", style: PublicType.figureHero,
                                 color: PublicColor.lcdInk)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 8) {
                    Text("Model average").publicText(PullsHistoryStyle.screenTitle, color: PullsHistoryStyle.late)
                    PublicFigure(PullsFormat.decimal(board.expected), style: PullsHistoryStyle.stat,
                                 color: PullsHistoryStyle.late)
                }
                .accessibilityElement(children: .combine)
            }
            Text(board.averageNote).publicText(PullsHistoryStyle.screenNote)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func timeline(_ board: PullsHistoryBoard) -> some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(board.sRanks) { pull in
                if pull.firstBeyondHoYo {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "archivebox")
                            .fixedPublicFont(.symbol(13, .medium))
                            .foregroundStyle(PublicColor.muted)
                        Text("Before \(board.keptSince). HoYo no longer lists these, but your archive keeps them.")
                            .publicText(PullsStyle.detail)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 14)
                    .accessibilityElement(children: .combine)
                } else if pull.id != board.sRanks.first?.id {
                    StationHairline()
                }
                NavigationLink {
                    PullsArrivalPage(pull: pull, channel: channel, model: board.model, expected: board.expected)
                } label: {
                    PullsStreakRow(pull: pull, model: board.model, expected: board.expected)
                }
                .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
            }
        }
        .padding(.horizontal, 16)
        .background { PublicSlabBacking(cornerRadius: PublicRadius.slab) }
    }

    private func won(_ record: PullsHistoryBoard.Record) -> some View {
        HStack(alignment: .top, spacing: 16) {
            PublicFigure(record.played > 0 ? "\(record.wins)" : "—",
                         unit: record.played > 0 ? " of \(record.played)" : nil,
                         style: PullsHistoryStyle.streak, unitStyle: PullsHistoryStyle.statUnit)
            VStack(alignment: .leading, spacing: 2) {
                Text(record.title).publicText(PullsHistoryStyle.rowTitle)
                Text(record.detail).publicText(PullsHistoryStyle.status).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }

    private func luck(_ board: PullsHistoryBoard, input: PullLuck.PercentileInput) -> some View {
        let item = board.record == nil ? "S-rank" : "Featured S-rank"
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(item) luck").publicText(PullsHistoryStyle.rowTitle)
                Spacer(minLength: 8)
                if let percentile = board.percentile {
                    let ordinal = PullsFormat.ordinal(percentile)
                    PublicFigure(ordinal.number, unit: ordinal.suffix, style: PullsStyle.percent,
                                 unitStyle: PullsStyle.percentUnit)
                } else {
                    PublicLoadingLine(width: 62, height: 20)
                }
            }
            if let percentile = board.percentile {
                PullsPercentileBar(fraction: Double(percentile) / 100)
            } else {
                PublicLoadingLine(height: 6)
            }
            HStack {
                Text("Unluckier")
                Spacer()
                Text("Median")
                Spacer()
                Text("Luckier")
            }
            .publicText(PullsStyle.caption)
            Text("\(input.observed) \(item.lowercasedFirst)\(input.observed == 1 ? "" : "s") in the "
                + "\(PullsFormat.number(input.pulls)) \(input.pulls == 1 ? "pull" : "pulls") since your first saved S-rank, "
                + "placed among every outcome of the model. Other players aren’t compared.")
                .publicText(PullsStyle.detail)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .publicSurface(.slab())
        .accessibilityElement(children: .combine)
    }
}

private extension String {
    var lowercasedFirst: String { self == "S-rank" ? self : prefix(1).lowercased() + dropFirst() }
}

private struct PullsStreakRow: View {
    let pull: PullsHistoryBoard.SRank
    let model: PityModel
    let expected: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 12) {
                PullsFace(face: pull.face, size: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(pull.face.name).publicText(PublicType.sheetTitle).publicLineLimit()
                    Text("\(pull.outcome) · \(pull.day)").publicText(PullsHistoryStyle.status).publicLineLimit()
                }
                Spacer(minLength: 8)
                PublicFigure(pull.figure, style: PullsHistoryStyle.streak,
                             color: pull.late == nil ? PublicColor.detail : nil)
            }
            if let late = pull.late {
                PullsMeter(fraction: Double(pull.pity) / Double(model.hardPity), tone: late > 0 ? .amber : .green)
                    .overlay {
                        GeometryReader { box in
                            Capsule().fill(PullsHistoryStyle.late)
                                .frame(width: 2, height: 12)
                                .padding(.horizontal, 2)
                                .background(PublicColor.recess)
                                .position(x: box.size.width * expected / Double(model.hardPity), y: box.size.height / 2)
                        }
                    }
                    .padding(.vertical, 3)
            } else {
                PullsUnknownStreak()
            }
            Text(pull.lead).publicText(PullsStyle.detail, color: PullsHistoryStyle.lead(pull.late))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 14)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(pull.face.name), \(pull.day)")
        .accessibilityValue("\(pull.outcome), pull \(pull.figure). \(pull.lead)")
    }
}

private struct PullsUnknownStreak: View {
    var body: some View {
        Canvas { context, size in
            var line = Path()
            line.move(to: CGPoint(x: 2, y: size.height / 2))
            line.addLine(to: CGPoint(x: size.width - 2, y: size.height / 2))
            context.stroke(line, with: .color(PublicColor.dimMetal),
                           style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [1, 7]))
        }
        .frame(height: 12)
        .accessibilityHidden(true)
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
            context.fill(Path(roundedRect: CGRect(x: size.width * fraction - 1, y: 0, width: 2, height: size.height),
                              cornerRadius: 1), with: .color(PublicColor.white))
        }
        .frame(height: 14)
        .accessibilityHidden(true)
    }
}
