import StationCore
import StationDesignKit
import SwiftUI

struct EndgameSeasonPanel: View {
    let season: EndgameSeason
    let now: Date
    let format: EndgameFormat
    let present: (PublicSheetRoute) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center) {
                Text(title).publicText(EndgameStyle.kicker)
                Spacer(minLength: 8)
                if season.showsChart {
                    HStack(spacing: 14) {
                        legend("Shiyu", EndgameStyle.shiyuLine)
                        legend("Assault", PublicColor.up)
                    }
                } else {
                    Text("Chart after \(EndgameSeason.chartMinimum) cycles").publicText(EndgameStyle.muted)
                }
            }
            .padding(.horizontal, 4)
            if season.showsChart {
                EndgameSeasonChart(season: season, format: format)
                    .frame(height: 150)
                    .padding(EdgeInsets(top: 10, leading: 12, bottom: 9, trailing: 12))
                .publicSurface(.well(radius: 16))
            } else {
                EndgameSeasonList(season: season, format: format) { present(.cycle($0)) }
            }
            HStack(spacing: 12) {
                Text(footer).publicText(EndgameStyle.detail).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 0)
                if season.showsChart {
                    Button("Every cycle") { present(.season(nil)) }.buttonStyle(.publicKey(.metal, compact: true))
                }
            }
            .padding(EdgeInsets(top: 2, leading: 4, bottom: 0, trailing: 4))
        }
    }

    private var title: String {
        guard season.showsChart, let first = season.rows.last?.opens else { return "SEASON · SO FAR" }
        let firstMonth = format.monthCaps(first), lastMonth = format.monthCaps(now)
        return firstMonth == lastMonth ? "SEASON · \(firstMonth)" : "SEASON · \(firstMonth) – \(lastMonth)"
    }

    private var footer: String {
        let count = season.rows.count
        let cycles = count == 1 ? "1 cycle" : "\(count) cycles"
        guard let since = season.since else { return cycles }
        return season.isAllFromHoYoLAB ? "\(cycles) · from HoYoLAB on \(format.day(since))"
            : "\(cycles) saved since \(format.day(since))"
    }

    private func legend(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: PublicRadius.tick).fill(color).frame(width: 14, height: 2)
            Text(title).publicText(EndgameStyle.legend)
        }
    }
}

private struct EndgameSeasonChart: View {
    let season: EndgameSeason
    let format: EndgameFormat

    var body: some View {
        GeometryReader { box in
            let plot = EndgamePlot(season: season, size: box.size, calendar: format.calendar)
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in plot.draw(in: &context) }
                if let hoyolabWindowX = plot.hoyolabWindowX {
                    Text("ON THIS PHONE · KEPT").publicText(EndgameStyle.chartKicker).offset(x: 2, y: 2)
                    Text("HOYOLAB\nLAST 2").publicText(EndgameStyle.chartKicker, color: PublicColor.detail)
                        .lineSpacing(0)
                        .offset(x: hoyolabWindowX + 5.5, y: 4)
                }
                ForEach(plot.ends, id: \.y) { end in
                    Text(EndgameFormat.number(end.score)).publicText(EndgameStyle.chartEnd, color: end.color)
                        .frame(width: box.size.width, alignment: .trailing)
                        .offset(y: end.y - 8)
                }
                ForEach(plot.months, id: \.x) { month in
                    Text(format.monthCaps(month.date)).publicText(EndgameStyle.month)
                        .offset(x: month.x, y: box.size.height + 6)
                }
            }
        }
        .padding(.bottom, 19)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Season chart")
        .accessibilityValue(summary)
    }

    private var summary: String {
        let shiyu = season.shiyuPoints.last?.score.map { "Shiyu Defense latest \(EndgameFormat.number($0))" }
        let assault = season.assaultPoints.last?.score.map { "Deadly Assault latest \(EndgameFormat.number($0))" }
        return [shiyu, assault].compactMap(\.self).joined(separator: ", ")
    }
}

private struct EndgamePlot {
    struct End {
        let score: Int
        let y: CGFloat
        let color: Color
    }

    struct Month {
        let date: Date
        let x: CGFloat
    }

    let season: EndgameSeason
    let size: CGSize
    let calendar: Calendar
    let start: Date
    let end: Date

    init(season: EndgameSeason, size: CGSize, calendar: Calendar) {
        self.season = season
        self.size = size
        self.calendar = calendar
        let dates = (season.shiyuPoints + season.assaultPoints).map(\.opens)
        start = (dates.min() ?? .now).addingTimeInterval(-2 * 86_400)
        end = dates.max() ?? .now
    }

    private var plotWidth: CGFloat { size.width - 65 }

    func x(_ date: Date) -> CGFloat {
        let span = end.timeIntervalSince(start)
        return 4 + (span > 0 ? CGFloat(date.timeIntervalSince(start) / span) : 1) * plotWidth
    }

    private func points(_ rows: [EndgameArchiveRow], band: ClosedRange<CGFloat>) -> [CGPoint] {
        let scores = rows.compactMap(\.score)
        let low = scores.min() ?? 0, high = scores.max() ?? 0
        return rows.compactMap { row in
            guard let score = row.score else { return nil }
            let share = high > low ? CGFloat(score - low) / CGFloat(high - low) : 0.5
            return CGPoint(x: x(row.opens), y: band.upperBound - share * (band.upperBound - band.lowerBound))
        }
    }

    var shiyu: [CGPoint] { points(season.shiyuPoints, band: size.height * 0.19...size.height * 0.47) }
    var assault: [CGPoint] { points(season.assaultPoints, band: size.height * 0.63...size.height * 0.92) }

    var hoyolabWindowX: CGFloat? {
        guard !season.isAllFromHoYoLAB, let from = season.hoyolabFrom else { return nil }
        return x(from) - 6
    }

    var ends: [End] {
        var ends: [End] = []
        if let score = season.shiyuPoints.last?.score, let point = shiyu.last {
            ends.append(End(score: score, y: point.y, color: PublicColor.text))
        }
        if let score = season.assaultPoints.last?.score, let point = assault.last {
            ends.append(End(score: score, y: point.y, color: EndgameStyle.fresh))
        }
        return ends
    }

    var months: [Month] {
        guard var month = calendar.dateInterval(of: .month, for: start)?.end else { return [] }
        var months: [Month] = []
        while month <= end {
            months.append(Month(date: month, x: x(month) - 6))
            guard let next = calendar.date(byAdding: .month, value: 1, to: month) else { break }
            month = next
        }
        return months
    }

    func draw(in context: inout GraphicsContext) {
        if let hoyolabWindowX {
            let region = CGRect(x: hoyolabWindowX, y: 0, width: size.width - hoyolabWindowX, height: size.height)
            context.fill(Path(roundedRect: region, cornerRadius: 4), with: .color(Color(rgba: 0xFFFFFF08)))
            var line = Path()
            line.move(to: CGPoint(x: hoyolabWindowX, y: 0))
            line.addLine(to: CGPoint(x: hoyolabWindowX, y: size.height))
            context.stroke(line, with: .color(PublicColor.detail), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }
        for y in [size.height * 0.483, size.height * 0.937] {
            var grid = Path()
            grid.move(to: CGPoint(x: 0, y: y))
            grid.addLine(to: CGPoint(x: size.width, y: y))
            context.stroke(grid, with: .color(Color(rgba: 0xFFFFFF0F)), lineWidth: 1)
        }
        series(shiyu, color: EndgameStyle.shiyuLine, halo: Color(rgba: 0xFFFFFF1F), head: PublicColor.white, in: &context)
        series(assault, color: PublicColor.up, halo: Color(rgba: 0x39D35333), head: EndgameStyle.fresh, in: &context)
    }

    private func series(_ points: [CGPoint], color: Color, halo: Color, head: Color, in context: inout GraphicsContext) {
        guard let last = points.last else { return }
        var line = Path()
        line.addLines(points)
        context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        for point in points.dropLast() {
            context.fill(Path(ellipseIn: CGRect(x: point.x - 2.2, y: point.y - 2.2, width: 4.4, height: 4.4)), with: .color(color))
        }
        context.fill(Path(ellipseIn: CGRect(x: last.x - 6.5, y: last.y - 6.5, width: 13, height: 13)), with: .color(halo))
        context.fill(Path(ellipseIn: CGRect(x: last.x - 3.5, y: last.y - 3.5, width: 7, height: 7)), with: .color(head))
    }
}

private struct EndgameSeasonList: View {
    let season: EndgameSeason
    let format: EndgameFormat
    let open: (EndgameCycleRef) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(season.rows.enumerated()), id: \.element.id) { index, row in
                if index > 0 { EndgameHairline(leading: 14) }
                Button { open(row.ref) } label: { line(row) }
                    .buttonStyle(EndgamePressStyle())
            }
        }
        .padding(.vertical, 4)
        .publicSurface(.well(radius: 16))
    }

    private func line(_ row: EndgameArchiveRow) -> some View {
        HStack(spacing: 10) {
            Text(format.day(row.opens))
                .publicText(EndgameStyle.listDate, color: row.isOpen ? nil : EndgameStyle.silver)
                .frame(width: 52, alignment: .leading)
            Circle().fill(dot(row)).frame(width: 6, height: 6)
            VStack(alignment: .leading, spacing: 0) {
                Text(row.ref.mode.title).publicText(EndgameStyle.listName).lineLimit(1)
                if let note = note(row) { Text(note).publicText(EndgameStyle.muted) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            EndgameMarkLabel(mark: row.mark, glyph: EndgameStyle.listGlyph)
            if let score = row.score {
                PublicFigure(EndgameFormat.number(score), style: EndgameStyle.sideFigure).frame(minWidth: 64, alignment: .trailing)
            }
        }
        .padding(EdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14))
        .frame(minHeight: 48)
        .contentShape(.rect)
    }

    private func dot(_ row: EndgameArchiveRow) -> Color {
        guard row.isOpen else { return PublicColor.muted }
        return row.ref.mode == .assault ? EndgameStyle.fresh : PublicColor.text
    }

    private func note(_ row: EndgameArchiveRow) -> String? {
        if row.isOpen { return "This cycle" }
        if row.isBest { return "Best so far" }
        let lastClosed = season.rows.first { $0.ref.mode == row.ref.mode && !$0.isOpen }
        return lastClosed?.ref == row.ref ? "Last cycle" : nil
    }
}

struct EndgameMarkLabel: View {
    let mark: EndgameArchiveRow.Mark
    var glyph: PublicTextStyle = EndgameStyle.listGlyph

    var body: some View {
        switch mark {
        case .rating(let rating): EndgameRatingGlyph(rating: rating, style: glyph)
        case .frontier(let frontier):
            Text("\(frontier)/\(ShiyuCycle.frontierCount)").publicText(EndgameStyle.detailFigure.colored(PublicColor.detail))
        case .stars(let stars):
            HStack(spacing: 4) {
                Text("\(stars)").publicText(EndgameStyle.detailFigure.colored(PublicColor.detail))
                AssaultMedallion(earned: stars > 0, size: 14)
            }.accessibilityElement(children: .ignore).accessibilityLabel("\(stars) of 9 stars")
        }
    }
}
