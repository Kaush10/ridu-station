import StationCore
import StationDesignKit
import SwiftUI

struct EndgameBody: View {
    let board: EndgameBoard
    let format: EndgameFormat
    let region: ServerRegion
    var hasSelectableBuffs = false
    let present: (PublicSheetRoute) -> Void
    var presentCodex: (CodexSheetRoute) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            EndgameShiyuSection(panel: board.shiyu, now: board.now, format: format)
            EndgameAssaultSection(panel: board.assault, now: board.now, format: format,
                                  hasSelectableBuffs: hasSelectableBuffs, present: present,
                                  presentCodex: presentCodex)
            if board.isLinked {
                if !board.season.rows.isEmpty {
                    EndgameUsageRow { present(.teams(nil)) }
                }
            } else {
                VStack(spacing: 10) {
                    EndgameLinkSlab { present(.account) }
                    Text(format.serverLine(region, resetsAt: board.resetsAt))
                        .publicText(EndgameStyle.muted)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(EdgeInsets(top: 22, leading: PublicMetric.gutter, bottom: 40, trailing: PublicMetric.gutter))
    }
}

private struct EndgameShiyuSection: View {
    let panel: EndgameBoard.ShiyuPanel
    let now: Date
    let format: EndgameFormat

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            EndgameSectionHeader("Shiyu Defense") {
                switch panel {
                case .live(let live): Text(format.range(live.cycle.opens, live.cycle.closes)).publicText(EndgameStyle.sectionMeta)
                case .resets(let opens, let closes): Text(format.range(opens, closes)).publicText(EndgameStyle.sectionMeta)
                case .unknown: EmptyView()
                }
            }
            switch panel {
            case .live(let live): EndgameShiyuCard(live: live, now: now, format: format)
            case .resets(_, let closes): EndgameShiyuResets(closes: closes, now: now, format: format)
            case .unknown: EndgameNotRead()
            }
        }
    }
}

private struct EndgameShiyuCard: View {
    let live: EndgameBoard.ShiyuLive
    let now: Date
    let format: EndgameFormat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                EndgameRatingWell(rating: live.cycle.outcome.rating)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Critical Node").publicText(EndgameStyle.rowTitle)
                    Text("\(state) · resets in \(EndgameFormat.spanText(live.cycle.closes.timeIntervalSince(now)))")
                        .publicText(EndgameStyle.detail)
                        .fixedSize()
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                trailing
            }
            if case .notAttempted = live.cycle.outcome, let toBeat = live.toBeat, let score = toBeat.score {
                EndgameToBeat(mark: toBeat.mark, score: score, best: live.best) {
                    EndgameScoreMarker(fraction: live.best?.score.map { Double(score) / Double(max(1, $0)) } ?? 1)
                }
            }
            EndgameFrontierWell(frontier: live.frontier)
            if !live.sides.isEmpty {
                VStack(spacing: 12) {
                    ForEach(Array(live.sides.enumerated()), id: \.element.number) { index, side in
                        if index > 0 { EndgameHairline() }
                        EndgameSideRow(side: side)
                    }
                }
            }
        }
        .padding(16)
        .publicSurface(.slab())
        .animation(PublicMotion.unlessReduced(PublicMotion.number, reduceMotion), value: live.score)
    }

    private var state: String {
        switch live.cycle.outcome {
        case .notAttempted: "Not run"
        case .reached: "Not reached"
        case .cleared(let rating, _, _): "Rating \(rating.rawValue)"
        }
    }

    @ViewBuilder private var trailing: some View {
        switch live.cycle.outcome {
        case .cleared(_, _, let score):
            VStack(alignment: .trailing, spacing: 0) {
                if let score { PublicFigure(EndgameFormat.number(score), style: EndgameStyle.figure) }
                if let best = live.best?.score {
                    Text(live.best?.ref == EndgameCycleRef(.shiyu, live.cycle.id) ? "season best" : "best \(EndgameFormat.number(best))")
                        .publicText(EndgameStyle.muted)
                }
            }
        case .reached(let frontier):
            VStack(alignment: .trailing, spacing: 0) {
                PublicFigure("\(frontier)/\(ShiyuCycle.frontierCount)", style: EndgameStyle.figure)
                Text("frontiers").publicText(EndgameStyle.muted)
            }
        case .notAttempted:
            EmptyView()
        }
    }
}

struct EndgameRatingWell: View {
    let rating: ShiyuCycle.Rating?

    var body: some View {
        Group {
            if let rating {
                EndgameRatingGlyph(rating: rating)
            } else {
                RoundedRectangle(cornerRadius: PublicRadius.tick).fill(EndgameStyle.dim).frame(width: 14, height: 2)
                    .accessibilityLabel("Not rated")
            }
        }
        .frame(width: 44, height: 44)
        .padding(6)
        .publicSurface(.well(radius: 14))
    }
}

private struct EndgameFrontierWell: View {
    let frontier: Int

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("FRONTIER").publicText(EndgameStyle.kicker)
                Spacer(minLength: 8)
                Text("\(Text("\(frontier)").foregroundStyle(PublicColor.text).fontWeight(.semibold)) of \(ShiyuCycle.frontierCount) cleared")
                    .publicText(EndgameStyle.sectionMeta.colored(PublicColor.detail))
                    .contentTransition(.numericText())
            }
            .accessibilityHidden(true)
            EndgameFrontierStrip(frontier: frontier)
        }
        .padding(EdgeInsets(top: 12, leading: 14, bottom: 10, trailing: 14))
        .publicSurface(.well(radius: 14))
    }
}

private struct EndgameSideRow: View {
    let side: EndgameBoard.ShiyuSide

    var body: some View {
        HStack(spacing: 12) {
            Text("Side \(side.number)").publicText(EndgameStyle.sideLabel).frame(width: 46, alignment: .leading)
            EndgameLineupFaces(lineup: side.lineup)
            VStack(alignment: .trailing, spacing: 0) {
                if let score = side.score {
                    PublicFigure(EndgameFormat.number(score), style: EndgameStyle.sideFigure)
                }
                if let seconds = side.clearSeconds {
                    Text("\(EndgameFormat.clear(seconds)) clear").publicText(EndgameStyle.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

private struct EndgameToBeat<Marker: View>: View {
    let mark: EndgameArchiveRow.Mark
    let score: Int
    let best: EndgameArchiveRow?
    let marker: Marker

    init(mark: EndgameArchiveRow.Mark, score: Int, best: EndgameArchiveRow?, @ViewBuilder marker: () -> Marker) {
        self.mark = mark
        self.score = score
        self.best = best
        self.marker = marker()
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("TO BEAT").publicText(EndgameStyle.kicker)
                Spacer(minLength: 8)
                Text("Last cycle \(Text("\(markText) · \(EndgameFormat.number(score))").foregroundStyle(PublicColor.text).fontWeight(.semibold))")
                    .publicText(EndgameStyle.sectionMeta.colored(PublicColor.detail))
            }
            marker
            HStack {
                Text(floor).publicText(EndgameStyle.caption)
                Spacer(minLength: 8)
                if let best, let bestScore = best.score {
                    Text("best \(bestMark(best))\(EndgameFormat.number(bestScore))").publicText(EndgameStyle.caption)
                }
            }
        }
        .padding(EdgeInsets(top: 12, leading: 14, bottom: 10, trailing: 14))
        .publicSurface(.well(radius: 14))
        .accessibilityElement(children: .combine)
    }

    private var markText: String {
        if case .stars(let stars) = mark { return "\(stars)★" }
        return mark.label
    }

    private var floor: String {
        if case .stars = mark { return "0 of \(AssaultCycle.maxStars)" }
        return "0"
    }

    private func bestMark(_ best: EndgameArchiveRow) -> String {
        if case .stars(let stars) = best.mark { return "\(stars)★ · " }
        return ""
    }
}

private struct EndgameScoreMarker: View {
    let fraction: Double

    var body: some View {
        PublicBar(0)
            .overlay {
                GeometryReader { box in
                    RoundedRectangle(cornerRadius: PublicRadius.tick)
                        .fill(PublicColor.figureDim)
                        .frame(width: 3, height: 14)
                        .position(x: box.size.width * min(max(fraction, 0), 1), y: box.size.height / 2)
                }
            }
            .padding(.vertical, 4)
    }
}

private struct EndgameStarMarker: View {
    let stars: Int

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<AssaultCycle.maxStars, id: \.self) { index in
                EndgameStarShape().fill(Color(rgba: 0xFFFFFF26)).frame(width: 16, height: 16)
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .trailing) {
                        if index == stars - 1 {
                            RoundedRectangle(cornerRadius: PublicRadius.tick).fill(PublicColor.figureDim).frame(width: 3, height: 20)
                                .offset(x: 1.5)
                        }
                    }
            }
        }
        .padding(.vertical, 2)
    }
}

private struct EndgameShiyuResets: View {
    let closes: Date
    let now: Date
    let format: EndgameFormat

    var body: some View {
        HStack(spacing: 14) {
            EndgameRatingWell(rating: nil)
            VStack(alignment: .leading, spacing: 2) {
                Text("Resets \(format.longDay(closes.addingTimeInterval(1)))").publicText(EndgameStyle.rowTitle)
                Text("at \(format.reset(closes))").publicText(EndgameStyle.detail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            EndgameCountdown(interval: closes.timeIntervalSince(now), style: EndgameStyle.figure, unitStyle: EndgameStyle.figure)
        }
        .padding(16)
        .publicSurface(.slab())
        .accessibilityElement(children: .combine)
    }
}

struct EndgameCountdown: View {
    let interval: TimeInterval
    let style: PublicTextStyle
    let unitStyle: PublicTextStyle
    var color: Color?

    var body: some View {
        let span = EndgameFormat.span(interval)
        HStack(alignment: .firstTextBaseline, spacing: unitStyle == style ? 6 : 1) {
            ForEach(Array(zip(span.value, span.units).enumerated()), id: \.offset) { _, part in
                PublicFigure(part.0, unit: part.1, style: style, unitStyle: unitStyle, color: color)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(EndgameFormat.spanText(interval))
    }
}

private struct EndgameNotRead: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Not read yet").publicText(EndgameStyle.rowTitle)
            Text("Scores arrive with the next HoYoLAB read.").publicText(EndgameStyle.detail)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(.slab())
    }
}

private struct EndgameAssaultSection: View {
    let panel: EndgameBoard.AssaultPanel
    let now: Date
    let format: EndgameFormat
    let hasSelectableBuffs: Bool
    let present: (PublicSheetRoute) -> Void
    let presentCodex: (CodexSheetRoute) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                EndgameSectionHeader("Deadly Assault") { header }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    summary.publicText(EndgameStyle.sectionMeta.colored(PublicColor.detail))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: 4)
                    if hasSelectableBuffs {
                        Button {
                            presentCodex(.stageBuffs(cycleId: nil))
                        } label: {
                            Text("Cycle buffs ›")
                                .publicText(EndgameStyle.sectionMeta, color: PublicColor.figureDim)
                                .fixedSize()
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 4)
            }
            switch panel {
            case .live(let live):
                if live.bossesTried == 0, let last = live.last, let score = last.score, case .stars(let stars) = last.mark {
                    EndgameToBeat(mark: last.mark, score: score, best: live.best) { EndgameStarMarker(stars: stars) }
                }
                ForEach(live.bosses) { boss in
                    EndgameBossCardView(boss: boss, format: format, isLinked: true,
                                        openFits: { present(.cycle(EndgameCycleRef(.assault, live.cycle.id))) },
                                        openDossier: { presentCodex(.bossDossier(bossName: boss.name, tab: .thisCycle)) },
                                        openBuffs: { presentCodex(.stageBuffs(cycleId: nil)) })
                }
            case .tallying(let tally):
                EndgameTallyCard(tally: tally, format: format)
                if let next = tally.next { EndgameNextAssault(next: next, now: now, format: format) }
            case .unlinked(_, _, let bosses):
                ForEach(bosses) { boss in
                    EndgameBossCardView(boss: boss, format: format, isLinked: false,
                                        openFits: {},
                                        openDossier: { presentCodex(.bossDossier(bossName: boss.name, tab: .thisCycle)) },
                                        openBuffs: { presentCodex(.stageBuffs(cycleId: nil)) })
                }
            case .unknown:
                EndgameNotRead()
            }
        }
    }

    @ViewBuilder private var header: some View {
        switch panel {
        case .live(let live): closesIn(live.cycle.closes)
        case .unlinked(_, let closes, _): closesIn(closes)
        case .tallying: Text("Closed").publicText(EndgameStyle.sectionMeta)
        case .unknown: EmptyView()
        }
    }

    private func closesIn(_ closes: Date) -> some View {
        let left = closes.timeIntervalSince(now)
        let urgent = left <= urgentWindow
        return Text("Closes in \(Text(EndgameFormat.spanText(left)).foregroundStyle(urgent ? PublicColor.amber : PublicColor.detail).fontWeight(urgent ? .semibold : .regular))")
            .publicText(EndgameStyle.sectionMeta)
    }

    private var summary: Text {
        switch panel {
        case .live(let live) where live.bossesTried == 0:
            return Text("Not attempted · \(format.range(live.cycle.opens, live.cycle.closes))")
        case .live(let live) where live.bossesTried < live.bosses.count:
            return Text("\(strong("\(live.cycle.stars)")) of \(AssaultCycle.maxStars) stars · \(strong("\(live.bossesTried)")) of \(live.bosses.count) bosses tried")
        case .live(let live):
            var line = Text("\(strong("\(live.cycle.stars)")) of \(AssaultCycle.maxStars) stars · \(strong(EndgameFormat.number(live.cycle.score)))")
            if let change = live.change {
                line = Text("\(line) · \(Text(EndgameFormat.signed(change)).foregroundStyle(change < 0 ? PublicColor.down : PublicColor.up).fontWeight(.bold)) on last cycle")
            }
            return line
        case .tallying(let tally):
            return Text("Final · \(format.range(tally.cycle.opens, tally.cycle.closes))")
        case .unlinked(let opens, let closes, _):
            return Text("\(format.range(opens, closes)) · \(format.weekday(closes)) \(format.reset(closes))")
        case .unknown:
            return Text("")
        }
    }

    private func strong(_ text: String) -> Text {
        Text(text).foregroundStyle(PublicColor.text).fontWeight(.semibold)
    }
}

struct EndgameBossCardView: View {
    let boss: EndgameBossCard
    let format: EndgameFormat
    let isLinked: Bool
    let openFits: () -> Void
    var openDossier: () -> Void = {}
    var openBuffs: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                EndgameBossArt(boss: boss)
                    .frame(width: 100, height: 116)
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(alignment: .top, spacing: 6) {
                            Text(boss.name).publicText(EndgameStyle.rowTitle).lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if boss.isAdversity {
                                CodexAdversityBadge()
                            }
                        }
                        EndgameBossTags(boss: boss, openBuffs: openBuffs)
                    }
                    Spacer(minLength: 8)
                    outcome
                }
                .padding(.vertical, 2)
                .frame(maxWidth: .infinity, minHeight: 116, alignment: .leading)
            }
            if let lineup = boss.run?.lineup {
                EndgameHairline()
                EndgameTeamRow(lineup: lineup)
            }
        }
        .padding(14)
        .publicSurface(.slab())
        .contentShape(.rect(cornerRadius: PublicRadius.slab))
        .onTapGesture(perform: openDossier)
        .accessibilityAction(named: "Open Boss Dossier", openDossier)
        .animation(PublicMotion.unlessReduced(PublicMotion.number, reduceMotion), value: boss.run?.score)
    }

    @ViewBuilder private var outcome: some View {
        if let run = boss.run {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 3) {
                    EndgameStars(lit: run.stars)
                    PublicFigure(EndgameFormat.number(run.score), style: EndgameStyle.bossFigure)
                }
                Spacer(minLength: 8)
                if let delta = run.delta {
                    EndgameDeltaStack(delta: delta, format: format).padding(.bottom, 3)
                }
            }
        } else {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    if isLinked {
                        Text("Not attempted").publicText(EndgameStyle.notAttempted)
                    }
                    if isLinked, let fits = boss.fits, fits > 0 {
                        Button(action: openFits) {
                            Text("\(fits) \(fits == 1 ? "team fits" : "teams fit") \u{203A}").publicText(EndgameStyle.detail)
                        }
                        .buttonStyle(.plain)
                    }
                }
                Spacer(minLength: 8)
                MetalKey("Scout", compact: true, action: openDossier)
                    .accessibilityIdentifier("endgame.scout.\(boss.shortName)")
            }
        }
    }
}

struct EndgameBossArt: View {
    let boss: EndgameBossCard
    var radius: CGFloat = 16

    var body: some View {
        EndgameArt(url: boss.art, name: boss.shortName, tint: boss.weaknesses.first?.tint ?? PublicColor.muted,
                   focus: UnitPoint(x: 0.5, y: 0.3), radius: radius, depth: radius < 12 ? .strip : .card,
                   initials: radius < 12 ? EndgameStyle.faceInitials : EndgameStyle.bossInitials)
    }
}

private struct EndgameBossTags: View {
    let boss: EndgameBossCard
    let openBuffs: () -> Void

    var body: some View {
        EndgameFlow(spacing: 6) {
            if boss.showsAllResZero {
                CodexAllResZeroPill()
            } else {
                ForEach(boss.weaknesses, id: \.self) { weakness in
                    CodexAttributePill(attribute: weakness, role: .weak)
                }
                if boss.run == nil {
                    ForEach(boss.resistances, id: \.self) { resistance in
                        CodexAttributePill(attribute: resistance, role: .resist)
                    }
                }
            }
            if boss.run == nil, let duration = boss.stunDuration {
                let mult = boss.stunMultiplier.map { " · \(CodexFormat.stunMultiplier($0))" } ?? ""
                CodexBadgeChip(label: "Stun \(CodexFormat.stunDuration(duration))\(mult)")
            }
            ForEach(boss.buffs, id: \.name) { buff in
                Button(action: openBuffs) {
                    EndgameTag(buff.name) {
                        ZStack {
                            Circle().fill(Color(rgba: 0xFFFFFF1A))
                            PublicRemoteImage(buff.icon, fit: true)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct EndgameTeamRow: View {
    let lineup: EndgameLineup

    var body: some View {
        HStack(spacing: 12) {
            EndgameLineupFaces(lineup: lineup)
            VStack(alignment: .trailing, spacing: 1) {
                Text(lineup.names).publicText(EndgameStyle.teamNames).lineLimit(1).minimumScaleFactor(0.8)
                if let bangboo = lineup.bangboo {
                    Text("with \(bangboo.name)").publicText(EndgameStyle.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .accessibilityHidden(true)
        }
    }
}

private struct EndgameTallyCard: View {
    let tally: EndgameBoard.AssaultTally
    let format: EndgameFormat

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 3) {
                        ForEach(0..<AssaultCycle.maxStars, id: \.self) { index in
                            EndgameStarShape()
                                .fill(index < tally.cycle.stars ? PublicColor.text : Color(rgba: 0xFFFFFF26))
                                .frame(width: 11, height: 11)
                        }
                    }
                    .accessibilityElement()
                    .accessibilityLabel("\(tally.cycle.stars) of \(AssaultCycle.maxStars) stars")
                    PublicFigure(EndgameFormat.number(tally.cycle.score), style: EndgameStyle.figure)
                }
                Spacer(minLength: 8)
                if let change = tally.change, let last = tally.last {
                    EndgameDeltaStack(delta: EndgameDelta(amount: change, since: last.opens), format: format)
                        .padding(.bottom, 3)
                }
            }
            EndgameHairline()
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    PublicBulbLamp(lit: true).frame(width: 14)
                    Text("Final score saved on this phone").publicText(EndgameStyle.detail)
                }
                if let rank = tally.cycle.topRankBasisPoints {
                    HStack(spacing: 10) {
                        Image(systemName: "circle.dotted").publicText(EndgameStyle.detail).frame(width: 14)
                        Text("Rank settling · Top \(EndgameFormat.topPercent(rank)) so far").publicText(EndgameStyle.detail)
                    }
                }
            }
        }
        .padding(16)
        .publicSurface(.slab())
        .accessibilityElement(children: .combine)
    }
}

private struct EndgameNextAssault: View {
    let next: EndgameBoard.AssaultNext
    let now: Date
    let format: EndgameFormat

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("NEXT ASSAULT").publicText(EndgameStyle.kicker)
                    Text("Opens \(format.weekdayDayTime(next.opens))").publicText(EndgameStyle.rowTitle)
                }
                Spacer(minLength: 8)
                EndgameCountdown(interval: next.opens.timeIntervalSince(now), style: EndgameStyle.figure,
                                 unitStyle: EndgameStyle.figure)
            }
            HStack(alignment: .top, spacing: 8) {
                ForEach(next.bosses) { boss in
                    VStack(spacing: 6) {
                        EndgameBossArt(boss: boss, radius: 12).frame(height: 64)
                        Text(boss.shortName).publicText(EndgameStyle.muted.colored(PublicColor.figureDim)).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(16)
        .publicSurface(.slab())
        .accessibilityElement(children: .combine)
    }
}

private struct EndgameLinkSlab: View {
    let link: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("HoYoLAB not linked").publicText(EndgameStyle.rowTitle)
                Text("Scores, stars and teams for each cycle").publicText(EndgameStyle.detail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            MetalKey("Link", action: link)
        }
        .padding(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 14))
        .publicSurface(.slab())
    }
}

private struct EndgameUsageRow: View {
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Team usage").publicText(EndgameStyle.rowTitle)
                    Text("Who you ran, and how each team scored").publicText(EndgameStyle.detail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").publicText(EndgameStyle.chevron)
            }
            .frame(height: 60)
            .padding(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
            .contentShape(.rect)
        }
        .buttonStyle(EndgamePressStyle())
        .publicSurface(.slab())
    }
}

struct EndgamePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.publicPressed(configuration.isPressed)
    }
}

struct EndgameFlow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private func rows(width: CGFloat, subviews: Subviews) -> [(indices: [Int], width: CGFloat, height: CGFloat)] {
        var rows: [(indices: [Int], width: CGFloat, height: CGFloat)] = []
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if let last = rows.last, last.width + spacing + size.width <= width {
                rows[rows.count - 1] = (last.indices + [index], last.width + spacing + size.width, max(last.height, size.height))
            } else {
                rows.append(([index], size.width, size.height))
            }
        }
        return rows
    }
}
