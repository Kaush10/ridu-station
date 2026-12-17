import StationCore
import StationDesignKit
import SwiftUI

struct EndgameSeasonSheet: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @State var mode: EndgameMode
    @State private var showsAll = false
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation

    var body: some View {
        let inputs = station.inputs
        let format = EndgameFormat(region: inputs.region)
        let season = station.endgameBoard.season
        StationDrawer(.workspace) {
            StationDrawerHeader("Season archive", subtitle: subtitle(season, format: format))
            let layout = typeSize.publicStacks ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                EndgameBestCard(title: "BEST SHIYU", row: season.rows.first { $0.ref.mode == .shiyu && $0.isBest }, format: format)
                EndgameBestCard(title: "BEST ASSAULT", row: season.rows.first { $0.ref.mode == .assault && $0.isBest }, format: format)
            }
            Picker("Mode", selection: $mode) {
                Text(EndgameMode.shiyu.title).tag(EndgameMode.shiyu)
                Text(EndgameMode.assault.title).tag(EndgameMode.assault)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .sensoryFeedback(PublicHaptics.segment, trigger: mode)
            EndgameArchiveList(rows: season.rows.filter { $0.ref.mode == mode }, now: inputs.now, format: format,
                               showsAll: $showsAll, present: { navigation.present($0, on: .endgame) },
                               canShare: inputs.account.role != nil)
        }
    }

    private func subtitle(_ season: EndgameSeason, format: EndgameFormat) -> String {
        let count = season.rows.count == 1 ? "1 cycle" : "\(season.rows.count) cycles"
        return season.since.map { "\(count) · since \(format.day($0))" } ?? count
    }
}

private struct EndgameBestCard: View {
    let title: String
    let row: EndgameArchiveRow?
    let format: EndgameFormat

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center) {
                Text(title).publicText(EndgameStyle.kicker)
                Spacer(minLength: 4)
                if let row {
                    if case .stars(let stars) = row.mark {
                        Text("\(stars) stars").publicText(EndgameStyle.sideFigure)
                    } else {
                        EndgameMarkLabel(mark: row.mark, glyph: EndgameStyle.bestGlyph)
                    }
                }
            }
            .frame(minHeight: 30)
            if let row, let score = row.score {
                VStack(alignment: .leading, spacing: 2) {
                    PublicFigure(EndgameFormat.number(score), style: EndgameStyle.figure)
                    Text(format.compactRange(row.opens, row.closes)).publicText(EndgameStyle.muted)
                }
            } else {
                Text("No score yet").publicText(EndgameStyle.detail)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(.slab())
        .accessibilityElement(children: .combine)
    }
}

private struct EndgameArchiveList: View {
    let rows: [EndgameArchiveRow]
    let now: Date
    let format: EndgameFormat
    @Binding var showsAll: Bool
    let present: (PublicSheetRoute) -> Void
    let canShare: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let folded = 6

    var body: some View {
        let shown = showsAll ? rows : Array(rows.prefix(Self.folded))
        let scale = EndgameBarScale(scores: rows.compactMap(\.score))
        let lastServed = rows.lastIndex { $0.availability == .onThisPhoneAndHoYoLAB }
        LazyVStack(spacing: 12) {
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, row in
                VStack(spacing: 12) {
                    EndgameArchiveLine(row: row, scale: scale, now: now, format: format, canShare: canShare, present: present)
                    if index == lastServed, index < rows.count - 1 {
                        EndgameHoYoLABDivider()
                    }
                }
            }
            if rows.count > shown.count, let oldest = rows.last {
                Button {
                    withAnimation(PublicMotion.unlessReduced(PublicMotion.reveal, reduceMotion)) { showsAll = true }
                } label: {
                    HStack {
                        Text("\(rows.count - shown.count) earlier, back to \(format.day(oldest.opens))").publicText(EndgameStyle.detail)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right").publicText(EndgameStyle.chevron)
                    }
                    .frame(minHeight: 32)
                    .contentShape(.rect)
                }
                .buttonStyle(EndgamePressStyle())
                .padding(.top, 2)
            }
            if rows.isEmpty {
                Text("No cycles kept yet").publicText(EndgameStyle.detail).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))
        .publicSurface(.slab())
    }
}

private struct EndgameArchiveLine: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let row: EndgameArchiveRow
    let scale: EndgameBarScale
    let now: Date
    let format: EndgameFormat
    let canShare: Bool
    let present: (PublicSheetRoute) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button { present(.cycle(row.ref)) } label: {
                let layout = typeSize.publicStacks ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                                                   : AnyLayout(HStackLayout(spacing: 10))
                layout {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(format.compactRange(row.opens, row.closes))
                            .publicText(row.isOpen ? EndgameStyle.listDate : EndgameStyle.detail.colored(EndgameStyle.silver))
                            .lineLimit(1)
                        if let note { Text(note).publicText(EndgameStyle.caption) }
                    }
                    .frame(width: typeSize.publicStacks ? nil : 106, alignment: .leading)
                    HStack(spacing: 10) {
                        EndgameMarkLabel(mark: row.mark, glyph: EndgameStyle.listGlyph)
                            .fixedSize().frame(minWidth: 28)
                        EndgameScoreBar(fraction: scale.fraction(row.score), isOpen: row.isOpen)
                        Text(row.score.map(EndgameFormat.number) ?? "–")
                            .publicText(row.isOpen || row.isBest ? EndgameStyle.detailFigure : EndgameStyle.detailFigure.colored(EndgameStyle.silver))
                            .fixedSize().frame(minWidth: 58, alignment: .trailing)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(EndgamePressStyle())
            if canShare {
                Button { present(.share(row.ref)) } label: {
                    Image(systemName: "square.and.arrow.up").publicText(EndgameStyle.shareIcon)
                        .frame(width: 20, height: 32)
                        .publicHitOutset(horizontal: 12, vertical: 6)
                }
                .buttonStyle(EndgamePressStyle())
                .accessibilityLabel("Share \(format.compactRange(row.opens, row.closes))")
            }
        }
    }

    private var note: String? {
        if row.isOpen { return "now · \(EndgameFormat.spanText(row.closes.timeIntervalSince(now))) left" }
        return row.isBest ? "best" : nil
    }
}

private struct EndgameScoreBar: View {
    let fraction: Double
    let isOpen: Bool

    var body: some View {
        Capsule()
            .fill(EndgameStyle.rail)
            .overlay(alignment: .leading) {
                GeometryReader { box in
                    Capsule()
                        .fill(isOpen ? AnyShapeStyle(LinearGradient(colors: [PublicColor.white, EndgameStyle.openSilver], startPoint: .leading, endPoint: .trailing))
                              : AnyShapeStyle(EndgameStyle.silverDeep))
                        .frame(width: box.size.width * min(max(fraction, 0), 1))
                }
            }
            .frame(height: 6)
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
    }
}

private struct EndgameHoYoLABDivider: View {
    var body: some View {
        HStack(spacing: 8) {
            dash
            Text("HoYoLAB stops here · kept on this phone").publicText(EndgameStyle.divider).lineLimit(1).fixedSize()
            dash
        }
        .padding(.vertical, 2)
    }

    private var dash: some View {
        Line().stroke(EndgameStyle.faint, style: StrokeStyle(lineWidth: 1, dash: [3, 3])).frame(height: 1)
    }

    private struct Line: Shape {
        nonisolated func path(in rect: CGRect) -> Path {
            var path = Path()
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            return path
        }
    }
}
