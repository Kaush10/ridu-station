import StationCore
import StationDesignKit
import SwiftUI

struct EndgameInstrument: View, @MainActor Equatable {
    let board: EndgameBoard
    let format: EndgameFormat
    let region: ServerRegion
    let expanded: Bool
    let present: (PublicSheetRoute) -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.board == rhs.board
            && lhs.format == rhs.format
            && lhs.region == rhs.region
            && lhs.expanded == rhs.expanded
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if board.assaultLeads {
                EndgameAssaultBay(panel: board.assault, bars: board.season.assaultBars, now: board.now)
                EndgameShiyuBay(panel: board.shiyu, bars: board.season.shiyuBars, now: board.now)
            } else {
                EndgameShiyuBay(panel: board.shiyu, bars: board.season.shiyuBars, now: board.now)
                EndgameAssaultBay(panel: board.assault, bars: board.season.assaultBars, now: board.now)
            }
            EndgameTrackView(track: board.track, format: format).padding(.top, 6)
            if expanded {
                EndgameSeasonPanel(season: board.season, now: board.now, format: format, present: present)
                    .padding(.top, 6)
            }
            Text(format.serverLine(region, resetsAt: board.resetsAt))
                .publicText(EndgameStyle.muted)
                .frame(maxWidth: .infinity)
                .padding(.top, 4)
        }
        .padding(EdgeInsets(top: 18, leading: 16, bottom: 4, trailing: 16))
    }
}

private struct EndgameBay<Mark: View, Figure: View, Trailing: View>: View {
    let title: String
    let trailing: Trailing
    let mark: Mark
    let figure: Figure
    let detail: Text
    let bars: [EndgameArchiveRow]

    init(_ title: String, detail: Text, bars: [EndgameArchiveRow], @ViewBuilder trailing: () -> Trailing,
         @ViewBuilder mark: () -> Mark, @ViewBuilder figure: () -> Figure) {
        self.title = title
        self.detail = detail
        self.bars = bars
        self.trailing = trailing()
        self.mark = mark()
        self.figure = figure()
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title.uppercased()).publicText(EndgameStyle.kicker)
                Spacer(minLength: 8)
                trailing
            }
            HStack(spacing: 12) {
                mark.frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 1) {
                    figure
                    detail.publicText(EndgameStyle.muted).publicLineLimit()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !bars.isEmpty { EndgameMiniBars(bars: bars) }
            }
        }
        .padding(EdgeInsets(top: 14, leading: 16, bottom: 12, trailing: 16))
        .publicSurface(.well(radius: 18))
        .accessibilityElement(children: .combine)
    }
}

private struct EndgameShiyuBay: View {
    let panel: EndgameBoard.ShiyuPanel
    let bars: [EndgameArchiveRow]
    let now: Date

    var body: some View {
        switch panel {
        case .live(let live):
            EndgameBay("Shiyu Defense", detail: detail(live), bars: bars) {
                EndgameBayCountdown(lead: "resets in", interval: live.cycle.closes.timeIntervalSince(now))
            } mark: {
                if let rating = live.cycle.outcome.rating { EndgameRatingGlyph(rating: rating) } else { EndgameBayDash() }
            } figure: {
                if let score = live.score {
                    PublicFigure(EndgameFormat.number(score), style: EndgameStyle.figure)
                } else {
                    PublicFigure("\(live.frontier)", unit: " of \(ShiyuCycle.frontierCount)", style: EndgameStyle.figure,
                                 unitStyle: EndgameStyle.unit)
                }
            }
        case .resets(_, let closes):
            EndgameBay("Shiyu Defense", detail: Text("Link HoYoLAB for scores"), bars: []) {
                EndgameBayCountdown(lead: "resets in", interval: closes.timeIntervalSince(now))
            } mark: {
                EndgameBayDash()
            } figure: {
                Text("Not linked").publicText(EndgameStyle.rowTitle)
            }
        case .unknown:
            EndgameBay("Shiyu Defense", detail: Text("Loads on next refresh"), bars: []) {
                EmptyView()
            } mark: {
                EndgameBayDash()
            } figure: {
                Text("Not read yet").publicText(EndgameStyle.rowTitle)
            }
        }
    }

    private func detail(_ live: EndgameBoard.ShiyuLive) -> Text {
        switch live.cycle.outcome {
        case .cleared: Text("Critical Node · Frontier \(live.frontier)")
        case .reached: Text("frontiers · Critical Node not reached")
        case .notAttempted: Text("frontiers · not run yet")
        }
    }
}

private struct EndgameAssaultBay: View {
    let panel: EndgameBoard.AssaultPanel
    let bars: [EndgameArchiveRow]
    let now: Date

    var body: some View {
        switch panel {
        case .live(let live):
            EndgameBay("Deadly Assault", detail: scoreLine(live.afterglow.revealedCycleScore, change: live.change), bars: bars) {
                EndgameBayCountdown(lead: "closes in", interval: live.cycle.closes.timeIntervalSince(now),
                                    urgent: live.cycle.closes.timeIntervalSince(now) <= urgentWindow)
            } mark: {
                EndgameAssaultMark()
            } figure: {
                stars(live.afterglow.revealedCycleStars)
            }
        case .tallying(let tally):
            EndgameBay("Deadly Assault", detail: Text("Final · \(scoreLine(tally.cycle.score, change: tally.change))"), bars: bars) {
                if let next = tally.next {
                    EndgameBayCountdown(lead: "next in", interval: next.opens.timeIntervalSince(now))
                } else {
                    Text("closed").publicText(EndgameStyle.muted)
                }
            } mark: {
                EndgameAssaultMark()
            } figure: {
                stars(tally.cycle.stars)
            }
        case .unlinked(_, let closes, _):
            EndgameBay("Deadly Assault", detail: Text("Link HoYoLAB for stars"), bars: []) {
                EndgameBayCountdown(lead: "closes in", interval: closes.timeIntervalSince(now),
                                    urgent: closes.timeIntervalSince(now) <= urgentWindow)
            } mark: {
                EndgameAssaultMark()
            } figure: {
                Text("Not linked").publicText(EndgameStyle.rowTitle)
            }
        case .unknown:
            EndgameBay("Deadly Assault", detail: Text("Loads on next refresh"), bars: []) {
                EmptyView()
            } mark: {
                EndgameAssaultMark()
            } figure: {
                Text("Not read yet").publicText(EndgameStyle.rowTitle)
            }
        }
    }

    private func stars(_ stars: Int) -> some View {
        PublicFigure("\(stars)", unit: " of \(AssaultCycle.maxStars) stars", style: EndgameStyle.figure, unitStyle: EndgameStyle.unit)
    }

    private func scoreLine(_ score: Int, change: Int?) -> Text {
        guard let change else { return Text(EndgameFormat.number(score)) }
        let delta = Text(EndgameFormat.signed(change)).foregroundStyle(change < 0 ? PublicColor.down : PublicColor.up).fontWeight(.bold)
        return Text("\(EndgameFormat.number(score)) · \(delta)")
    }
}

private struct EndgameBayDash: View {
    var body: some View {
        RoundedRectangle(cornerRadius: PublicRadius.tick).fill(EndgameStyle.dim).frame(width: 16, height: 2)
    }
}

private struct EndgameBayCountdown: View {
    let lead: String
    let interval: TimeInterval
    var urgent = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(lead).publicText(EndgameStyle.muted)
            EndgameCountdown(interval: interval, style: EndgameStyle.countdownFigure,
                             unitStyle: EndgameStyle.muted.colored(urgent ? PublicColor.amber : PublicColor.muted),
                             color: urgent ? PublicColor.amber : nil)
        }
        // The bay's title wraps before "resets in" does, which would read as "resets 6d 18h in".
        .fixedSize()
    }
}

private struct EndgameMiniBars: View {
    let bars: [EndgameArchiveRow]

    var body: some View {
        let scores = bars.compactMap(\.score)
        let low = scores.min() ?? 0, high = scores.max() ?? 0
        HStack(alignment: .bottom, spacing: 5) {
            ForEach(bars) { row in
                VStack(spacing: 3) {
                    bar(row, low: low, high: high)
                    Text(row.isOpen ? "now" : label(row.mark))
                        .publicText(EndgameStyle.barLabel, color: row.isOpen ? PublicColor.figureDim : nil)
                        .lineLimit(1)
                        .fixedSize()
                }
                .frame(minWidth: 12)
            }
        }
        .frame(height: 52, alignment: .bottom)
        .accessibilityHidden(true)
    }

    private func label(_ mark: EndgameArchiveRow.Mark) -> String {
        if case .frontier(let frontier) = mark { return "\(frontier)" }
        return mark.label
    }

    private func bar(_ row: EndgameArchiveRow, low: Int, high: Int) -> some View {
        let height: CGFloat = row.score.map { score in
            high > low ? 20 + 14 * CGFloat(score - low) / CGFloat(high - low) : 27
        } ?? 3
        let colors: [Color] = row.isOpen ? [PublicColor.white, EndgameStyle.openSilver] : [EndgameStyle.silver, EndgameStyle.silverDeep]
        return RoundedRectangle(cornerRadius: EndgameStyle.seasonSlotRadius)
            .fill(row.score == nil ? AnyShapeStyle(PublicColor.lampOff) : AnyShapeStyle(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)))
            .frame(width: 12, height: height)
            .publicCastShadow(row.isOpen && row.score != nil ? Color(rgba: 0xFFFFFF40) : .clear, radius: 4, shape: .continuous(EndgameStyle.seasonSlotRadius))
    }
}

private struct EndgameTrackView: View {
    let track: EndgameResetTrack
    let format: EndgameFormat

    var body: some View {
        let kinds = track.pins.map(\.kind)
        VStack(spacing: 7) {
            HStack {
                ForEach(EndgameResetTrack.Kind.allCases.filter(kinds.contains), id: \.self) { kind in
                    if kind != EndgameResetTrack.Kind.allCases.first(where: kinds.contains) { Spacer(minLength: 8) }
                    HStack(spacing: 6) {
                        EndgameTrackDot(kind: kind)
                        Text(kind.title).publicText(EndgameStyle.legend, color: kind == .assaultOpens ? PublicColor.detail : nil)
                    }
                }
            }
            .padding(.horizontal, 4)
            EndgameTrackWell(track: track)
                .frame(height: 34)
                .publicSurface(.well(radius: 11))
            EndgameWeightedRow(weights: Array(repeating: 1, count: track.days.count), spacing: 0) {
                ForEach(Array(track.days.enumerated()), id: \.offset) { index, day in
                    let numbered = index == 0 || index == track.days.count - 1 || track.pins.contains { $0.day == index }
                    Text(numbered ? format.weekdayDay(day) : format.weekday(day))
                        .publicText(EndgameStyle.trackDay, color: index == 0 ? EndgameStyle.silver : nil)
                        .lineLimit(1)
                        .fixedSize()
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 10)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Resets this week")
        .accessibilityValue(track.pins.map { "\($0.kind.title) \(format.weekday(track.days[min($0.day, track.days.count - 1)]))" }
            .joined(separator: ", "))
    }
}

private struct EndgameTrackWell: View {
    let track: EndgameResetTrack

    var body: some View {
        let track = track
        Canvas { context, size in
            let rail = CGRect(x: 10, y: (size.height - 12) / 2, width: size.width - 20, height: 12)
            context.fill(Path(roundedRect: rail, cornerRadius: 4), with: .color(EndgameStyle.track))
            let elapsed = CGRect(x: rail.minX, y: rail.minY, width: rail.width * track.elapsed, height: rail.height)
            let elapsedPath = UnevenRoundedRectangle(topLeadingRadius: 4, bottomLeadingRadius: 4).path(in: elapsed)
            context.fill(elapsedPath, with: .linearGradient(Gradient(colors: [EndgameStyle.dim, PublicColor.machined]),
                                                            startPoint: CGPoint(x: 0, y: rail.minY), endPoint: CGPoint(x: 0, y: rail.maxY)))
            let day = rail.width / CGFloat(EndgameResetTrack.dayCount)
            for index in 1..<EndgameResetTrack.dayCount {
                context.fill(Path(CGRect(x: rail.minX + day * CGFloat(index), y: rail.minY, width: 1, height: rail.height)),
                             with: .color(PublicColor.ground))
            }
            var closing = Path()
            for pin in track.pins {
                let dot = CGRect(x: rail.minX + rail.width * pin.fraction - 4, y: rail.midY - 4, width: 8, height: 8)
                switch pin.kind {
                case .assaultCloses:
                    closing.addEllipse(in: dot)
                case .assaultOpens:
                    context.stroke(Path(ellipseIn: dot.insetBy(dx: 1, dy: 1)), with: .color(EndgameStyle.silverDeep), lineWidth: 2)
                case .shiyuResets:
                    context.fill(Path(ellipseIn: dot), with: .color(EndgameStyle.silver))
                }
            }
            if !closing.isEmpty {
                var glow = context
                glow.addFilter(.shadow(color: PublicColor.amber.opacity(0.6), radius: 4))
                glow.fill(closing, with: .color(PublicColor.amber))
            }
            let now = CGRect(x: rail.minX + rail.width * track.elapsed - 1.5, y: (size.height - 24) / 2, width: 3, height: 24)
            context.fill(Path(roundedRect: now, cornerRadius: 2), with: .color(PublicColor.white))
        }
    }
}

private struct EndgameTrackDot: View {
    let kind: EndgameResetTrack.Kind

    var body: some View {
        Group {
            switch kind {
            case .assaultCloses: Circle().fill(PublicColor.amber).publicCastShadow(PublicColor.amber.opacity(0.6), radius: 3, shape: .capsule)
            case .assaultOpens: Circle().strokeBorder(EndgameStyle.silverDeep, lineWidth: 2)
            case .shiyuResets: Circle().fill(EndgameStyle.silver)
            }
        }
        .frame(width: 8, height: 8)
    }
}

extension EndgameResetTrack.Kind {
    var title: String {
        switch self {
        case .assaultCloses: "Assault closes"
        case .assaultOpens: "next opens"
        case .shiyuResets: "Shiyu resets"
        }
    }
}
