import StationCore
import StationDesignKit
import SwiftUI

struct EndgameBody: View, @MainActor Equatable {
    let board: EndgameBoard
    let format: EndgameFormat
    let region: ServerRegion
    var hasSelectableBuffs = false
    /// What an unread panel says while a read is out or the station is offline.
    var read = EndgameReadState()
    var savedScans = EndgameSquadScanSavedGroups(thisCycle: [], earlierCycles: [])
    /// `openSquadScan` and `openSavedScan` animate and size art by these, so a change must bring in new closures.
    var reduceMotion = false
    var displayScale: CGFloat = 1
    let present: (PublicSheetRoute) -> Void
    var presentCodex: (CodexSheetRoute) -> Void = { _ in }
    var openAfterglow: (EndgameAfterglowPlan, String?) -> Void = { _, _ in }
    var openSquadScan: () -> Void = {}
    var openSavedScan: (EndgameScanRecord) -> Void = { _ in }
    var openPullAdvisor: () -> Void = {}

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.board == rhs.board
            && lhs.format == rhs.format
            && lhs.region == rhs.region
            && lhs.hasSelectableBuffs == rhs.hasSelectableBuffs
            && lhs.read == rhs.read
            && lhs.savedScans == rhs.savedScans
            && lhs.reduceMotion == rhs.reduceMotion
            && lhs.displayScale == rhs.displayScale
    }

    var body: some View {
        let canShowScan = EndgameSquadScanPlanner.canShowEntry(board: board)
        let isFolded = EndgameSquadScanPlanner.isFolded(board: board)
        let scanBosses = EndgameSquadScanPlanner.primaryBossCards(from: board)
        let showsTopEntry = canShowScan && !isFolded

        VStack(alignment: .leading, spacing: 0) {
            if showsTopEntry {
                EndgameSquadScanPreBattleEntry(
                    bosses: scanBosses,
                    saved: savedScans,
                    format: format,
                    onOpenScan: openSquadScan,
                    onSelectSaved: openSavedScan
                )
                .padding(.bottom, 22)
            }

            VStack(alignment: .leading, spacing: 28) {
                if board.assaultLeads {
                    EndgameAssaultSection(panel: board.assault, now: board.now, format: format, isLinked: board.isLinked,
                                          read: read, hasSelectableBuffs: hasSelectableBuffs,
                                          foldedScanBosses: canShowScan && isFolded ? scanBosses : nil,
                                          savedScans: savedScans, savedSquads: board.savedSquads,
                                          present: present, presentCodex: presentCodex,
                                          openAfterglow: openAfterglow,
                                          openSquadScan: openSquadScan, openSavedScan: openSavedScan)
                    shiyuSection
                } else {
                    shiyuSection
                    EndgameAssaultSection(panel: board.assault, now: board.now, format: format, isLinked: board.isLinked,
                                          read: read, hasSelectableBuffs: hasSelectableBuffs,
                                          foldedScanBosses: canShowScan && isFolded ? scanBosses : nil,
                                          savedScans: savedScans, savedSquads: board.savedSquads,
                                          present: present, presentCodex: presentCodex,
                                          openAfterglow: openAfterglow,
                                          openSquadScan: openSquadScan, openSavedScan: openSavedScan)
                }
                if board.isLinked {
                    EndgameFooterMenuSlab(season: board.season.rows.isEmpty ? nil : board.season, format: format,
                                          present: present, openPullAdvisor: openPullAdvisor)
                } else {
                    VStack(spacing: 10) {
                        EndgameLinkSlab { present(.account) }
                        EndgameFooterMenuSlab(season: nil, format: format, present: present, openPullAdvisor: openPullAdvisor)
                        Text(format.serverLine(region, resetsAt: board.resetsAt))
                            .publicText(EndgameStyle.muted)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .padding(EdgeInsets(top: showsTopEntry ? 8 : 22, leading: PublicMetric.gutter, bottom: 40, trailing: PublicMetric.gutter))
    }

    private var shiyuSection: some View {
        EndgameShiyuSection(panel: board.shiyu, now: board.now, format: format, isLinked: board.isLinked, read: read) {
            presentCodex(.shiyuFrontiers())
        }
    }
}

private struct EndgameShiyuSection: View {
    let panel: EndgameBoard.ShiyuPanel
    let now: Date
    let format: EndgameFormat
    let isLinked: Bool
    let read: EndgameReadState
    let openFrontiers: () -> Void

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
            case .live(let live): EndgameShiyuCard(live: live, now: now)
            case .resets(_, let closes): EndgameShiyuResets(closes: closes, now: now, format: format)
            case .unknown: EndgameNotRead(isLinked: isLinked, read: read)
            }
            ShiyuFrontierLink(open: openFrontiers)
        }
    }
}

private struct EndgameShiyuCard: View {
    let live: EndgameBoard.ShiyuLive
    let now: Date
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                EndgameRatingWell(rating: live.cycle.outcome.rating)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Critical Node").publicText(EndgameStyle.rowTitle)
                    Text("\(state) · resets in \(EndgameFormat.spanText(live.cycle.closes.timeIntervalSince(now)))")
                        .publicText(EndgameStyle.detail)
                        .publicLineLimit()
                        .minimumScaleFactor(0.85)
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    if typeSize.publicStacks { trailing }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !typeSize.publicStacks { trailing }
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
            VStack(alignment: typeSize.publicStacks ? .leading : .trailing, spacing: 0) {
                if let score { PublicFigure(EndgameFormat.number(score), style: EndgameStyle.figure) }
                if let best = live.best?.score {
                    Text(live.best?.ref == EndgameCycleRef(.shiyu, live.cycle.id) ? "season best" : "best \(EndgameFormat.number(best))")
                        .publicText(EndgameStyle.muted)
                }
            }
        case .reached(let frontier):
            VStack(alignment: typeSize.publicStacks ? .leading : .trailing, spacing: 0) {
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
        .publicSurface(.well(radius: PublicRadius.instrument))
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
        .publicSurface(.well(radius: PublicRadius.instrument))
    }
}

private struct EndgameSideRow: View {
    let side: EndgameBoard.ShiyuSide
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.publicStacks ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                                           : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Text("Side \(side.number)").publicText(EndgameStyle.sideLabel).publicLineLimit()
                .frame(minWidth: 46, alignment: .leading)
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
        .publicSurface(.well(radius: PublicRadius.instrument))
        .accessibilityElement(children: .combine)
    }

    private var markText: String {
        if case .stars(let stars) = mark { return "\(stars) stars" }
        return mark.label
    }

    private var floor: String {
        if case .stars = mark { return "0 of \(AssaultCycle.maxStars)" }
        return "0"
    }

    private func bestMark(_ best: EndgameArchiveRow) -> String {
        if case .stars(let stars) = best.mark { return "\(stars) stars · " }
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
                AssaultSeal().fill(EndgameStyle.unlitStarWhite).frame(width: 16, height: 16)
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

/// Whether the read that fills an unread panel is out, and whether the station is offline.
struct EndgameReadState: Hashable {
    /// Linked: the HoYoLAB read. Guest: the rotation feed.
    var reading = false
    var offline = false
}

private struct EndgameNotRead: View {
    let isLinked: Bool
    let read: EndgameReadState

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                if read.reading {
                    PublicLoadingIndicator(title)
                        .transition(.opacity)
                }
                Text(title).publicText(EndgameStyle.rowTitle).contentTransition(.opacity)
            }
            Text(detail)
                .publicText(EndgameStyle.detail)
                .contentTransition(.opacity)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(.slab())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title). \(detail)")
        .animation(PublicMotion.headFade, value: read)
    }

    private var title: String {
        if read.reading { return isLinked ? "Reading HoYoLAB…" : "Loading rotation…" }
        return isLinked ? "Scores unavailable" : "Lineup unavailable"
    }

    private var detail: String {
        if read.reading { return isLinked ? "Loading scores." : "Loading bosses and dates." }
        if read.offline {
            return isLinked ? "Reconnect to load scores."
                : "Reconnect to load this rotation, or link HoYoLAB."
        }
        return isLinked ? "Scores load on the next refresh." : "Connect to load this rotation, or link HoYoLAB."
    }
}

private struct EndgameAssaultSection: View {
    let panel: EndgameBoard.AssaultPanel
    let now: Date
    let format: EndgameFormat
    let isLinked: Bool
    let read: EndgameReadState
    let hasSelectableBuffs: Bool
    var foldedScanBosses: [EndgameBossCard]?
    var savedScans = EndgameSquadScanSavedGroups(thisCycle: [], earlierCycles: [])
    var savedSquads: [EndgameBossCard.ID: EndgameSavedSquad] = [:]
    let present: (PublicSheetRoute) -> Void
    let presentCodex: (CodexSheetRoute) -> Void
    let openAfterglow: (EndgameAfterglowPlan, String?) -> Void
    var openSquadScan: () -> Void = {}
    var openSavedScan: (EndgameScanRecord) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            EndgameSectionHeader("Deadly Assault") { header }
            if case .unlinked(let opens, let closes, _) = panel {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(format.range(opens, closes)) · \(format.weekday(closes)) \(format.reset(closes))")
                        .publicText(EndgameStyle.sectionMeta)
                        .publicLineLimit()
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: 4)
                    if hasSelectableBuffs {
                        Button {
                            presentCodex(.stageBuffs(cycleId: nil))
                        } label: {
                            Text("Cycle buffs ›")
                                .publicText(EndgameStyle.sectionMeta, color: PublicColor.figureDim)
                                .fixedSize()
                                .publicHitOutset(horizontal: 8, vertical: 14)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 4)
            }
            switch panel {
            case .live(let live):
                EndgameAssaultHeroSlab(live: live, now: now, format: format,
                                       openCycle: { present(.cycle(EndgameCycleRef(.assault, live.cycle.id))) },
                                       openAfterglow: { openAfterglow(live.afterglow, nil) })
                if let foldedScanBosses {
                    EndgameSquadScanFoldedRow(
                        bosses: foldedScanBosses,
                        saved: savedScans,
                        format: format,
                        onOpenScan: openSquadScan,
                        onSelectSaved: openSavedScan
                    )
                }
                if live.bossesTried == 0, let last = live.last, let score = last.score, case .stars(let stars) = last.mark {
                    EndgameToBeat(mark: last.mark, score: score, best: live.best) { EndgameStarMarker(stars: stars) }
                }
                ForEach(live.bosses) { boss in
                    let isSealed = live.afterglow.isSealed(boss: boss.name)
                    let isNewBest = !isSealed && live.afterglow.isNewBest(boss: boss.name)
                    let sealedBaseline = isSealed ? live.afterglow.baseline(for: boss.name) : nil
                    EndgameBossCardView(
                        boss: boss,
                        format: format,
                        isLinked: true,
                        isSealed: isSealed,
                        sealedBaseline: sealedBaseline,
                        isNewBest: isNewBest,
                        savedSquad: savedSquads[boss.id],
                        openFits: { present(.cycle(EndgameCycleRef(.assault, live.cycle.id))) },
                        openDossier: {
                            if isSealed {
                                openAfterglow(live.afterglow, boss.name)
                            } else {
                                presentCodex(.bossDossier(bossName: boss.name, tab: .thisCycle))
                            }
                        },
                        openBuffs: { presentCodex(.stageBuffs(cycleId: nil)) },
                        openSavedScan: openSavedScan
                    )
                }
            case .tallying(let tally):
                EndgameTallyCard(tally: tally, format: format)
                if let next = tally.next { EndgameNextAssault(next: next, now: now, format: format) }
            case .unlinked(_, _, let bosses):
                ForEach(bosses) { boss in
                    EndgameBossCardView(
                        boss: boss,
                        format: format,
                        isLinked: false,
                        savedSquad: savedSquads[boss.id],
                        openFits: {},
                        openDossier: { presentCodex(.bossDossier(bossName: boss.name, tab: .thisCycle)) },
                        openBuffs: { presentCodex(.stageBuffs(cycleId: nil)) },
                        openSavedScan: openSavedScan
                    )
                }
            case .unknown:
                EndgameNotRead(isLinked: isLinked, read: read)
            }
        }
    }

    @ViewBuilder private var header: some View {
        switch panel {
        case .live(let live):
            Text(format.range(live.cycle.opens, live.cycle.closes)).publicText(EndgameStyle.sectionMeta)
        case .unlinked(_, let closes, _):
            let left = closes.timeIntervalSince(now)
            let urgent = left <= urgentWindow
            Text("Closes in \(Text(EndgameFormat.spanText(left)).foregroundStyle(urgent ? PublicColor.amber : PublicColor.detail).fontWeight(urgent ? .semibold : .regular))")
                .publicText(EndgameStyle.sectionMeta)
        case .tallying(let tally):
            Text("Final · \(format.range(tally.cycle.opens, tally.cycle.closes))").publicText(EndgameStyle.sectionMeta)
        case .unknown:
            EmptyView()
        }
    }
}

private struct EndgameAssaultHeroSlab: View {
    let live: EndgameBoard.AssaultLive
    let now: Date
    let format: EndgameFormat
    let openCycle: () -> Void
    let openAfterglow: () -> Void
    @State private var sealedTapPulse = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let plan = live.afterglow
        let shownScore = plan.revealedCycleScore
        let shownStars = plan.revealedCycleStars
        let shownChange = live.change
        let primaryBosses = Array(live.bosses.filter { !$0.isAdversity }.prefix(3))
        let remaining = max(0, AssaultCycle.maxStars - shownStars)

        Button {
            if plan.hasPendingCeremony {
                sealedTapPulse += 1
                openAfterglow()
            } else {
                openCycle()
            }
        } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("THIS CYCLE").publicText(EndgameStyle.kicker)
                        PublicFigure(EndgameFormat.number(shownScore), style: EndgameStyle.assaultCycleFigure)
                        if let shownChange {
                            let deltaColor = shownChange < 0 ? PublicColor.down : PublicColor.up
                            Text("\(Text(EndgameFormat.signed(shownChange)).foregroundStyle(deltaColor).fontWeight(.bold))  vs last cycle")
                                .publicText(EndgameStyle.sectionMeta.colored(PublicColor.muted))
                                .publicLineLimit()
                                .minimumScaleFactor(0.85)
                        } else if live.bossesTried == 0 {
                            Text("Not attempted").publicText(EndgameStyle.detail)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    EndgameDotMatrixClock(digits: EndgameFormat.clockDigits(live.cycle.closes.timeIntervalSince(now)),
                                          caption: format.resetCaption(live.cycle.closes))
                }

                EndgameStarRackWell(bosses: primaryBosses, plan: plan)

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if plan.hasPendingCeremony {
                        Text(plan.revealTitle)
                            .publicText(EndgameStyle.starsToGo, color: PublicColor.amber)
                        Spacer(minLength: 8)
                        Text("Tap to reveal ›").publicText(EndgameStyle.sectionMeta)
                    } else if remaining == 0 {
                        Text("9 of 9 cleared").publicText(EndgameStyle.starsToGo, color: PublicColor.up)
                        Spacer(minLength: 8)
                        if let rank = live.cycle.topRankBasisPoints {
                            Text("Top \(EndgameFormat.topPercent(rank))").publicText(EndgameStyle.sectionMeta)
                        } else {
                            Text("All 3 bosses cleared").publicText(EndgameStyle.sectionMeta)
                        }
                    } else {
                        Text(remaining == 1 ? "1 star to go" : "\(remaining) stars to go")
                            .publicText(EndgameStyle.starsToGo)
                        Spacer(minLength: 8)
                        Text(holdsSummary(bosses: primaryBosses, plan: plan))
                            .publicText(EndgameStyle.sectionMeta)
                            .publicLineLimit()
                            .minimumScaleFactor(0.85)
                    }
                }
                .padding(.horizontal, 2)
            }
            .padding(16)
            .publicSurface(.slab())
            .contentShape(.rect(cornerRadius: PublicRadius.slab))
        }
        .buttonStyle(EndgamePressStyle())
        .sensoryFeedback(PublicHaptics.afterglowTap, trigger: sealedTapPulse)
        .animation(PublicMotion.unlessReduced(PublicMotion.number, reduceMotion), value: shownScore)
        .accessibilityElement(children: .combine)
    }

    private func holdsSummary(bosses: [EndgameBossCard], plan: EndgameAfterglowPlan) -> String {
        let missing: [(label: String, left: Int)] = bosses.compactMap { boss in
            let stars = plan.isSealed(boss: boss.name)
                ? (plan.baseline(for: boss.name)?.stars ?? 0)
                : (boss.run?.stars ?? 0)
            let left = max(0, EndgameStars.perBoss - stars)
            guard left > 0 else { return nil }
            return (boss.rackLabel, left)
        }
        .sorted { lhs, rhs in
            if lhs.left != rhs.left { return lhs.left > rhs.left }
            return lhs.label < rhs.label
        }
        guard let first = missing.first else { return "All 3 bosses cleared" }
        var parts = ["\(first.label) holds \(first.left)"]
        for item in missing.dropFirst() {
            parts.append("\(item.label) \(item.left)")
        }
        return parts.joined(separator: " · ")
    }
}

private struct EndgameStarRackWell: View {
    let bosses: [EndgameBossCard]
    let plan: EndgameAfterglowPlan

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(bosses.enumerated()), id: \.element.id) { index, boss in
                if index > 0 { Spacer(minLength: 6) }
                let sealed = plan.isSealed(boss: boss.name)
                let litStars = sealed
                    ? (plan.baseline(for: boss.name)?.stars ?? 0)
                    : (boss.run?.stars ?? 0)
                VStack(spacing: 6) {
                    HStack(spacing: 4) {
                        ForEach(0..<EndgameStars.perBoss, id: \.self) { starIndex in
                            EndgameRackSocket(lit: starIndex < litStars, pulsing: sealed && starIndex >= litStars)
                        }
                    }
                    Text(boss.rackLabel)
                        .publicText(EndgameStyle.caption)
                        .lineLimit(1)
                }
            }
        }
        .padding(EdgeInsets(top: 12, leading: 14, bottom: 10, trailing: 14))
        .publicSurface(.well(radius: PublicRadius.instrument))
        .accessibilityHidden(true)
    }
}

private struct EndgameRackSocket: View {
    let lit: Bool
    let pulsing: Bool
    var body: some View {
        VisibleActivity { running in
            if running && pulsing && !lit {
                PhaseAnimator([false, true]) { breathe in
                    socket(breathe: breathe)
                } animation: { _ in PublicMotion.afterglowSealedPulse }
            } else {
                socket(breathe: false)
            }
        }
        .frame(width: 28, height: 28)
    }

    @ViewBuilder private func socket(breathe: Bool) -> some View {
        if lit {
            ZStack {
                PublicSurface(shape: .rounded(EndgameStyle.socketRadius), paints: [.solid(PublicColor.bezel)],
                              shadows: [.inset(0, 1, 0, 0, 0xFFFFFF1F), .outer(0, 0, 0, 1, 0x000000FF)])
                    .equatable()
                AssaultSeal()
                    .fill(PublicColor.text)
                    .frame(width: 15, height: 15)
            }
        } else {
            ZStack {
                PublicSurface(shape: .rounded(EndgameStyle.socketRadius), paints: [.solid(PublicColor.recess)],
                              shadows: [.inset(0, 1, 3, 0, 0x000000B3), .outer(0, 0, 0, 1, 0x000000FF),
                                        .outer(0, 0, 10, 0, 0xFFB40026)])
                    .equatable()
                RadialGradient(
                    stops: [
                        .init(color: PublicColor.amber.opacity(breathe ? 0.34 : 0.15), location: 0),
                        .init(color: PublicColor.amber.opacity(0.03), location: 0.70),
                    ],
                    center: .center,
                    startRadius: 0,
                    endRadius: 16
                )
                .clipShape(.rect(cornerRadius: EndgameStyle.socketRadius))
                AssaultSeal()
                    .fill(breathe ? PublicColor.amber.opacity(0.75) : EndgameStyle.socketAmberInk)
                    .frame(width: 15, height: 15)
            }
        }
    }
}

struct EndgameBossCardView: View {
    let boss: EndgameBossCard
    let format: EndgameFormat
    let isLinked: Bool
    var isSealed = false
    var sealedBaseline: EndgameAfterglowRecord.RunBaseline?
    var isNewBest = false
    var savedSquad: EndgameSavedSquad?
    let openFits: () -> Void
    var openDossier: () -> Void = {}
    var openBuffs: () -> Void = {}
    var openSavedScan: (EndgameScanRecord) -> Void = { _ in }
    @State private var sealedTapPulse = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                EndgameBossStage(url: boss.art, name: boss.shortName, weakness: boss.weaknesses.first,
                                 mode: .card, sealedGlint: isSealed)
                    .frame(height: 212)
                if boss.isAdversity {
                    CodexAdversityBadge()
                        .padding(14)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(boss.name)
                        .publicText(EndgameStyle.bossStageTitle)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .publicGlow(PublicColor.black.opacity(0.8), radius: 2, y: 1)
                    EndgameBossTags(boss: boss, openBuffs: openBuffs)
                }
                .frame(maxWidth: 230, alignment: .leading)
                .padding(16)
            }
            .frame(height: 212)
            // Clipped as a group, the art takes one corner clip instead of a mask on each of its layers.
            .compositingGroup()
            .clipShape(.rect(topLeadingRadius: PublicRadius.slab, topTrailingRadius: PublicRadius.slab))

            VStack(alignment: .leading, spacing: 12) {
                outcome
                if let lineup = boss.run?.lineup {
                    EndgameHairline()
                    EndgameTeamRow(lineup: lineup)
                }
            }
            .padding(14)
        }
        .publicSurface(.slab())
        .contentShape(.rect(cornerRadius: PublicRadius.slab))
        .onTapGesture {
            if isSealed { sealedTapPulse += 1 }
            openDossier()
        }
        .sensoryFeedback(PublicHaptics.afterglowTap, trigger: sealedTapPulse)
        .accessibilityAction(named: isSealed ? "Reveal new result" : "Open Boss Dossier", openDossier)
        .animation(PublicMotion.unlessReduced(PublicMotion.number, reduceMotion), value: boss.run?.score)
    }

    @ViewBuilder private var outcome: some View {
        if let run = boss.run {
            let shownStars = isSealed ? (sealedBaseline?.stars ?? 0) : run.stars
            let shownScore = isSealed ? (sealedBaseline?.score ?? 0) : run.score
            let remaining = max(0, EndgameStars.perBoss - shownStars)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        EndgameStars(lit: shownStars, size: 14, spacing: 4)
                        if isNewBest {
                            Text("NEW BEST")
                                .publicText(EndgameStyle.newBestBadge)
                        } else if !isSealed && remaining > 0 {
                            Text("\(remaining) to go").publicText(EndgameStyle.bossRemaining)
                        }
                    }
                    PublicFigure(EndgameFormat.number(shownScore), style: EndgameStyle.bossFigure)
                    if isSealed {
                        Text("New result · sealed")
                            .publicText(EndgameStyle.sealedTag)
                            .padding(.top, 1)
                    }
                }
                Spacer(minLength: 8)
                if !isSealed, let delta = run.delta {
                    EndgameDeltaStack(delta: delta, format: format, label: "vs last cycle")
                        .padding(.bottom, 3)
                }
            }
        } else if let savedSquad {
            EndgameSavedSquadRow(saved: savedSquad) { openSavedScan(savedSquad.record) }
                .accessibilityIdentifier("endgame.savedSquad.\(boss.shortName)")
        } else {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    if isLinked {
                        Text("Not attempted").publicText(EndgameStyle.notAttempted)
                    } else if let specialty = boss.suggestedSpecialty {
                        Text("\(specialty.rawValue) suggested").publicText(EndgameStyle.muted)
                    }
                    if isLinked, let fits = boss.fits, fits > 0 {
                        Button(action: openFits) {
                            Text("\(fits) \(fits == 1 ? "team fits" : "teams fit") \u{203A}").publicText(EndgameStyle.detail)
                                .publicHitOutset(vertical: 14)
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

private struct EndgameSavedSquadRow: View {
    let saved: EndgameSavedSquad
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("Your saved squad").publicText(EndgameStyle.starsToGo)
                    Spacer(minLength: 8)
                    EndgameSquadGradeLamp(grade: saved.squad.grade)
                    Text(saved.squad.grade.word).publicText(EndgameStyle.scanGradeWord).lineLimit(1).fixedSize()
                    Image(systemName: "chevron.right").publicText(EndgameStyle.chevron)
                }
                EndgameTeamRow(lineup: saved.lineup)
            }
            .contentShape(.rect)
        }
        .buttonStyle(EndgamePressStyle())
        .accessibilityLabel("Your saved squad, \(saved.squad.grade.accessibilityLabel). \(saved.lineup.names)")
        .accessibilityHint("Opens the saved scan")
    }
}

struct EndgameBossArt: View {
    let boss: EndgameBossCard
    var radius: CGFloat = 16

    var body: some View {
        EndgameBossStage(url: boss.art, name: boss.shortName, weakness: boss.weaknesses.first,
                         mode: .thumbnail(radius: radius))
            .clipShape(.rect(cornerRadius: radius))
    }
}

private struct EndgameBossTags: View {
    let boss: EndgameBossCard
    let openBuffs: () -> Void

    var body: some View {
        PublicFlowLayout(spacing: 6) {
            if boss.showsAllResZero {
                CodexAllResZeroPill()
            } else {
                ForEach(boss.weaknesses, id: \.self) { weakness in
                    HStack(spacing: 4) {
                        if weakness != .wind {
                            EndgameAttributeGlyph(attribute: weakness, size: 12)
                        }
                        Text("Weak · \(weakness.rawValue)")
                            .publicText(EndgameStyle.stageChip,
                                        color: weakness == .wind ? Attribute.wind.tint : EndgameStyle.stageChipInk)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    .padding(EdgeInsets(top: 2, leading: weakness == .wind ? 7 : 5, bottom: 2, trailing: 7))
                    .background(EndgameStyle.stageChipGround, in: .rect(cornerRadius: 6))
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
                    HStack(spacing: 4) {
                        ZStack {
                            Circle().fill(EndgameStyle.stageChipGround)
                            Image(systemName: Self.buffSymbol(for: buff.name))
                                .fixedPublicFont(.symbol(8.5, .bold))
                                .foregroundStyle(EndgameStyle.stageChipInk)
                            PublicRemoteImage(buff.icon, fit: true)
                        }
                        .frame(width: 14, height: 14)
                        Text(buff.name).publicText(EndgameStyle.stageChip).lineLimit(1).fixedSize()
                    }
                    .padding(EdgeInsets(top: 2, leading: 4, bottom: 2, trailing: 7))
                    .background(EndgameStyle.stageChipGround, in: .rect(cornerRadius: 6))
                    // Every tag opens the same sheet, so areas that overlap the next line of tags do no harm.
                    .publicHitOutset(vertical: 13)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private static func buffSymbol(for name: String) -> String {
        let lower = name.lowercased()
        if lower.contains("stun") { return "bolt.circle.fill" }
        if lower.contains("anomaly") { return "sparkles" }
        if lower.contains("assist") { return "arrow.trianglehead.2.clockwise" }
        return "circle.hexagongrid.fill"
    }
}

struct EndgameTeamRow: View {
    let lineup: EndgameLineup
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 12) {
            EndgameLineupFaces(lineup: lineup)
            VStack(alignment: .trailing, spacing: 1) {
                Text(lineup.names).publicText(EndgameStyle.teamNames).publicLineLimit().minimumScaleFactor(0.8)
                    .multilineTextAlignment(typeSize > .large ? .trailing : .leading)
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
                            AssaultSeal()
                                .fill(index < tally.cycle.stars ? PublicColor.text : EndgameStyle.unlitStarWhite)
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
                        EndgameBossArt(boss: boss, radius: PublicRadius.well).frame(height: 64)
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

private struct EndgameFooterMenuSlab: View {
    let season: EndgameSeason?
    let format: EndgameFormat
    let present: (PublicSheetRoute) -> Void
    let openPullAdvisor: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if let season {
                row("Trophy shelf", action: { present(.season(.assault)) }) {
                    Text(shelfSubtitle(season)).publicText(EndgameStyle.sectionMeta).publicLineLimit().minimumScaleFactor(0.85)
                }
                EndgameHairline()
                row("Team usage", action: { present(.teams(.assault)) }) {
                    Text("Teams used and scores per cycle").publicText(EndgameStyle.detail)
                }
                EndgameHairline()
            }
            row("Pull Advisor", action: openPullAdvisor) {
                Text("Best unowned agent for your roster").publicText(EndgameStyle.detail)
            }
            .accessibilityIdentifier("endgame.pullAdvisor.entry")
        }
        .padding(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
        .publicSurface(.slab())
    }

    private func row(_ title: String, action: @escaping () -> Void,
                     @ViewBuilder subtitle: () -> some View) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).publicText(EndgameStyle.rowTitle)
                    subtitle()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").publicText(EndgameStyle.chevron)
            }
            .padding(.vertical, 8)
            .frame(minHeight: 60)
            .contentShape(.rect)
        }
        .buttonStyle(EndgamePressStyle())
    }

    private func shelfSubtitle(_ season: EndgameSeason) -> String {
        if let bestAssault = season.rows.first(where: { $0.ref.mode == .assault && $0.isBest }),
           let score = bestAssault.score,
           case .stars(let stars) = bestAssault.mark {
            return "Best \(stars) stars · \(EndgameFormat.number(score)) · \(format.range(bestAssault.opens, bestAssault.closes))"
        }
        if let bestShiyu = season.rows.first(where: { $0.ref.mode == .shiyu && $0.isBest }),
           let score = bestShiyu.score {
            return "Best \(bestShiyu.mark.label) · \(EndgameFormat.number(score)) · \(format.range(bestShiyu.opens, bestShiyu.closes))"
        }
        return "Kept on this phone"
    }
}

struct EndgamePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.publicPressed(configuration.isPressed)
    }
}
