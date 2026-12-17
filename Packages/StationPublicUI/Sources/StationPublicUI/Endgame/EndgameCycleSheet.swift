import StationCore
import StationDesignKit
import SwiftUI

struct EndgameCycleSheet: View {
    let ref: EndgameCycleRef?
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation

    var body: some View {
        let inputs = station.inputs
        let format = EndgameFormat(region: inputs.region)
        let detail = ref.flatMap { EndgameCycleDetail(inputs, ref: $0) }
        StationDrawer(.workspace) {
            StationDrawerHeader(ref?.mode.title ?? "Endgame", subtitle: subtitle(for: detail, format: format)) {
                if let ref, detail != nil, inputs.account.role != nil {
                    Button {
                        navigation.present(.share(ref), on: .endgame)
                    } label: {
                        Label("Share card", systemImage: "square.and.arrow.up")
                            .labelStyle(.iconOnly)
                            .fixedPublicFont(.symbol(15, .semibold))
                            .foregroundStyle(PublicColor.text)
                            .frame(width: 36, height: 36)
                            .publicSurface(.metalKey(shape: .capsule))
                            .publicHitOutset(horizontal: 4, vertical: 4)
                    }
                    .buttonStyle(EndgamePressStyle())
                    .accessibilityLabel("Share card")
                }
            }
            switch detail {
            case .assault(let assault):
                EndgameAssaultDetail(detail: assault, now: inputs.now, format: format)
            case .shiyu(let shiyu):
                EndgameShiyuDetail(detail: shiyu, now: inputs.now, format: format)
                EndgameSectionHeader("Frontiers") { EmptyView() }
                ShiyuFrontierDetails(cycleID: inputs.clock.day(containing: shiyu.cycle.opens).description)
            case nil:
                Text("Cycle results unavailable.").publicText(EndgameStyle.detail)
            }
        }
    }

    private func subtitle(for detail: EndgameCycleDetail?, format: EndgameFormat) -> String? {
        switch detail {
        case .assault(let assault):
            format.range(assault.row.opens, assault.row.closes)
        case .shiyu(let shiyu):
            format.range(shiyu.row.opens, shiyu.row.closes)
        case nil:
            nil
        }
    }
}

private struct EndgameAssaultDetail: View {
    let detail: EndgameCycleDetail.Assault
    let now: Date
    let format: EndgameFormat

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            EndgameDetailHero(row: detail.row, now: now, format: format, stats: stats) {
                VStack(alignment: .trailing, spacing: 6) {
                    EndgameStarCells(lit: detail.cycle.stars)
                    Text("\(Text("\(detail.cycle.stars)").foregroundStyle(PublicColor.text).fontWeight(.semibold)) of \(AssaultCycle.maxStars) stars")
                        .publicText(EndgameStyle.muted)
                }
            }
            let buffs = detail.bosses.flatMap { boss in boss.buffs.map { (boss, $0) } }
            if !buffs.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    EndgameSectionHeader("Stage buffs") { EmptyView() }
                    VStack(spacing: 0) {
                        ForEach(Array(buffs.enumerated()), id: \.offset) { index, item in
                            if index > 0 { EndgameHairline(leading: 48) }
                            EndgameBuffRow(boss: item.0, buff: item.1)
                        }
                    }
                    .padding(EdgeInsets(top: 4, leading: 14, bottom: 4, trailing: 14))
                    .publicSurface(.slab())
                }
            }
            if detail.suggestion != nil || !detail.cover.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    EndgameSectionHeader("Teams that fit") {
                        Text("From agents you own").publicText(EndgameStyle.sectionMeta)
                    }
                    if let suggestion = detail.suggestion { EndgameSuggestionCard(suggestion: suggestion) }
                    if !detail.cover.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(Array(detail.cover.enumerated()), id: \.element.id) { index, cover in
                                if index > 0 { EndgameHairline(leading: 46) }
                                EndgameCoverRow(cover: cover)
                            }
                        }
                        .padding(EdgeInsets(top: 4, leading: 14, bottom: 4, trailing: 14))
                        .publicSurface(.slab())
                    }
                }
            }
            if let last = detail.last { EndgameLastCycle(row: last, format: format) }
        }
    }

    private var stats: [EndgameStat] {
        var stats: [EndgameStat] = []
        if let change = detail.scoreChange {
            stats.append(EndgameStat("Score", EndgameFormat.signed(change), color: change < 0 ? PublicColor.down : PublicColor.up))
        }
        if let change = detail.starsChange {
            stats.append(EndgameStat("Stars", change == 0 ? "same" : EndgameFormat.signed(change),
                                     color: change == 0 ? EndgameStyle.silver : change < 0 ? PublicColor.down : PublicColor.up))
        }
        if let rank = detail.cycle.topRankBasisPoints {
            stats.append(EndgameStat("Rank", "Top \(EndgameFormat.topPercent(rank))"))
        }
        stats.append(EndgameStat.closing(detail.row, now: now, format: format))
        return stats
    }
}

private struct EndgameShiyuDetail: View {
    let detail: EndgameCycleDetail.Shiyu
    let now: Date
    let format: EndgameFormat

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            EndgameDetailHero(row: detail.row, now: now, format: format, stats: stats) {
                VStack(alignment: .trailing, spacing: 4) {
                    EndgameRatingGlyph(rating: detail.cycle.outcome.rating)
                    Text("\(Text("\(detail.cycle.outcome.frontier)").foregroundStyle(PublicColor.text).fontWeight(.semibold)) of \(ShiyuCycle.frontierCount) frontiers")
                        .publicText(EndgameStyle.muted)
                }
            }
            if !detail.sides.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    EndgameSectionHeader("Critical Node") { EmptyView() }
                    VStack(spacing: 12) {
                        ForEach(Array(detail.sides.enumerated()), id: \.element.number) { index, side in
                            if index > 0 { EndgameHairline() }
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text("Side \(side.number)").publicText(EndgameStyle.sideLabel)
                                    Spacer(minLength: 8)
                                    if let score = side.score {
                                        PublicFigure(EndgameFormat.number(score), style: EndgameStyle.sideFigure)
                                    }
                                    if let seconds = side.clearSeconds {
                                        Text("\(EndgameFormat.clear(seconds)) clear").publicText(EndgameStyle.muted)
                                    }
                                }
                                EndgameTeamRow(lineup: side.lineup)
                            }
                        }
                    }
                    .padding(16)
                    .publicSurface(.slab())
                }
            }
            if let last = detail.last { EndgameLastCycle(row: last, format: format) }
        }
    }

    private var stats: [EndgameStat] {
        var stats: [EndgameStat] = []
        if let change = detail.scoreChange {
            stats.append(EndgameStat("Score", EndgameFormat.signed(change), color: change < 0 ? PublicColor.down : PublicColor.up))
        }
        stats.append(EndgameStat("Frontier", "\(detail.cycle.outcome.frontier) of \(ShiyuCycle.frontierCount)"))
        if let rank = detail.cycle.topRankBasisPoints {
            stats.append(EndgameStat("Rank", "Top \(EndgameFormat.topPercent(rank))"))
        }
        stats.append(EndgameStat.closing(detail.row, now: now, format: format))
        return stats
    }
}

struct EndgameStat: Hashable {
    let label: String
    let value: String
    var color: Color = PublicColor.text

    init(_ label: String, _ value: String, color: Color = PublicColor.text) {
        self.label = label
        self.value = value
        self.color = color
    }

    static func closing(_ row: EndgameArchiveRow, now: Date, format: EndgameFormat) -> EndgameStat {
        guard row.isOpen else { return EndgameStat("Closed", format.day(row.closes.addingTimeInterval(-1)), color: EndgameStyle.silver) }
        let urgent = row.closes.timeIntervalSince(now) <= urgentWindow
        return EndgameStat("Closes", "\(format.weekday(row.closes)) \(format.reset(row.closes))",
                           color: urgent ? PublicColor.amber : PublicColor.text)
    }
}

private struct EndgameDetailHero<Mark: View>: View {
    let row: EndgameArchiveRow
    let now: Date
    let format: EndgameFormat
    @Environment(\.dynamicTypeSize) private var typeSize
    let stats: [EndgameStat]
    let mark: Mark

    init(row: EndgameArchiveRow, now: Date, format: EndgameFormat, stats: [EndgameStat], @ViewBuilder mark: () -> Mark) {
        self.row = row
        self.now = now
        self.format = format
        self.stats = stats
        self.mark = mark()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.isOpen ? "THIS CYCLE" : "FINAL").publicText(EndgameStyle.kicker)
                    PublicFigure(row.score.map(EndgameFormat.number) ?? "–", style: EndgameStyle.heroFigure)
                }
                Spacer(minLength: 8)
                mark
            }
            EndgameHairline()
            let columns = typeSize > .large ? min(2, stats.count) : stats.count
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .topLeading),
                                     count: max(1, columns)), spacing: 12) {
                ForEach(stats, id: \.self) { stat in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(stat.label).publicText(EndgameStyle.muted)
                        Text(stat.value).publicText(EndgameStyle.stat, color: stat.color).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))
        .publicSurface(.well(radius: 18))
        .accessibilityElement(children: .combine)
    }
}

private struct EndgameStarCells: View {
    let lit: Int

    var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<AssaultCycle.maxStars / EndgameStars.perBoss, id: \.self) { group in
                HStack(spacing: 3) {
                    ForEach(0..<EndgameStars.perBoss, id: \.self) { index in
                        let on = group * EndgameStars.perBoss + index < lit
                        RoundedRectangle(cornerRadius: PublicRadius.indicator)
                            .fill(on ? AnyShapeStyle(LinearGradient(colors: [PublicColor.white, EndgameStyle.openSilver], startPoint: .top, endPoint: .bottom))
                                  : AnyShapeStyle(PublicColor.lampOff))
                            .frame(width: 9, height: 12)
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}

private struct EndgameBuffRow: View {
    let boss: EndgameBossCard
    let buff: AssaultCycle.Buff

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Text(String(buff.name.prefix(1))).publicText(EndgameStyle.buffInitial)
                PublicRemoteImage(buff.icon, fit: true)
            }
            .frame(width: 26, height: 26)
            .padding(5)
            .publicSurface(.well(radius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text("\(buff.name)\(Text(" · \(boss.shortName)").foregroundStyle(PublicColor.muted))")
                    .publicText(EndgameStyle.buffTitle)
                if !buff.text.isEmpty {
                    Text(buff.text).publicText(EndgameStyle.detail).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }
}

private struct EndgameSuggestionCard: View {
    let suggestion: EndgameCycleDetail.Suggestion

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                EndgameBossArt(boss: suggestion.boss, radius: 10).frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(suggestion.boss.name).publicText(EndgameStyle.rowTitle).publicLineLimit()
                    HStack(spacing: 4) {
                        EndgameAttributeGlyph(attribute: suggestion.weakness, size: 12)
                        Text("Weak to \(suggestion.weakness.rawValue)\(stars)").publicText(EndgameStyle.detail).publicLineLimit()
                    }
                }
            }
            HStack(spacing: 6) {
                ForEach(suggestion.agents) { EndgameFaceChip(face: $0) }
                VStack(alignment: .trailing, spacing: 1) {
                    Text(suggestion.agents.map(\.name).joined(separator: " · ")).publicText(EndgameStyle.teamNames).publicLineLimit()
                    Text("all \(suggestion.weakness.rawValue), none ran").publicText(EndgameStyle.muted)
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
            .publicSurface(.well(radius: 14))
        }
        .padding(14)
        .publicSurface(.slab())
        .accessibilityElement(children: .combine)
    }

    private var stars: String {
        guard let run = suggestion.boss.run else { return " · not tried" }
        return " · \(run.stars) of \(EndgameStars.perBoss) stars now"
    }
}

private struct EndgameCoverRow: View {
    let cover: EndgameCycleDetail.Cover

    var body: some View {
        HStack(spacing: 12) {
            EndgameBossArt(boss: cover.boss, radius: 8).frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(cover.boss.shortName).publicText(EndgameStyle.listName).publicLineLimit()
                Text(line).publicText(EndgameStyle.detail).publicLineLimit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(cover.agent == nil ? "No fit" : "Fits")
                .publicText(EndgameStyle.detailFigure, color: cover.agent == nil ? PublicColor.muted : PublicColor.up)
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    private var line: String {
        let weak = "Weak to \(cover.weakness.rawValue)"
        guard let agent = cover.agent else { return "\(weak) · nobody covered it" }
        return "\(weak) · \(agent) covers it"
    }
}

private struct EndgameLastCycle: View {
    let row: EndgameArchiveRow
    let format: EndgameFormat

    var body: some View {
        HStack {
            Text("Last cycle · \(format.compactRange(row.opens, row.closes))").publicText(EndgameStyle.detail)
            Spacer(minLength: 8)
            Text(([markText] + [row.score.map(EndgameFormat.number)]).compactMap(\.self).joined(separator: " · "))
                .publicText(EndgameStyle.detailFigure.colored(EndgameStyle.silver))
        }
        .padding(EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14))
        .publicSurface(.well(radius: 14))
        .accessibilityElement(children: .combine)
    }

    private var markText: String {
        if case .stars(let stars) = row.mark { return "\(stars) stars" }
        return row.mark.label
    }
}
