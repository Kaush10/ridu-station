import StationCore
import StationDesignKit
import SwiftUI

struct BuildOverview: View {
    let board: BuildBoard
    let region: ServerRegion

    var body: some View {
        switch board.state {
        case .graded(let report):
            BuildGradeCard(board: board, report: report, region: region)
            if let weakest = board.weakest { BuildWeakestCard(weakest: weakest, setName: board.slot(weakest.slot)?.setName) }
            if !board.breakpoints.isEmpty {
                BuildSectionHeader(title: "Stat breakpoints", trailing: report.roleClass.displayName)
                BuildBreakpoints(breakpoints: board.breakpoints)
            }
        case .unbuilt(let discs):
            BuildProgressCard(board: board, discs: discs)
            BuildSuggestedCard(board: board)
        case .ungraded:
            BuildUngradedCard(board: board)
        case .kit:
            BuildSuggestedCard(board: board)
        case .noProfile:
            BuildProgressCard(board: board, discs: board.slots.count)
        }
    }
}

struct BuildGradeCard: View {
    let board: BuildBoard
    let report: BuildGrade.Report
    let region: ServerRegion

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .bottom, spacing: 16) {
                Text(report.tier.rawValue).publicText(BuildStyle.tier).fixedSize()
                VStack(alignment: .leading, spacing: 2) {
                    Text("Precision").publicText(BuildStyle.label)
                    Text(BuildFormat.precision(report.precision)).publicText(BuildStyle.precision).lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .padding(.bottom, 3)
                Spacer(minLength: 0)
                if let since = board.sinceBaseline, since.delta.magnitude >= 0.05 {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(BuildFormat.delta(since.delta))
                            .publicText(BuildStyle.delta, color: since.delta > 0 ? PublicColor.up : PublicColor.down)
                        Text("since \(EventsFormat(region: region).day(since.since))").publicText(BuildStyle.label)
                    }
                    .padding(.bottom, 3)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(BuildFormat.rolls(report.effectiveRolls)).publicText(BuildStyle.ceilingFigure)
                    Text(" / \(GradingFormat.whole(report.calibratedCeiling)) eff. rolls · \(report.roleClass.displayName) ceiling")
                        .publicText(BuildStyle.ceiling)
                }
                BuildRollMeter(fraction: report.effectiveRolls / max(report.calibratedCeiling, 1))
                Text("Ceiling: the four best legal lines per slot for this role, at average upgrade luck.")
                    .publicText(BuildStyle.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
            BuildStyle.hairline.frame(height: 1)
            HStack(alignment: .firstTextBaseline) {
                Text(report.roleClass.displayName).publicText(BuildStyle.rowTitle)
                Spacer(minLength: 8)
                Text(board.sets.filter { $0.pieces >= 2 }.map { "\($0.pieces >= 4 ? 4 : 2)pc \($0.name)" }.joined(separator: " · "))
                    .publicText(BuildStyle.body)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
        .padding(16)
        .background { BuildStyle.card.equatable() }
        .accessibilityElement(children: .combine)
    }
}

struct BuildRollMeter: View {
    let fraction: Double
    var cells = 50

    var body: some View {
        let lit = Int((min(max(fraction, 0), 1) * Double(cells)).rounded())
        HStack(spacing: 2) {
            ForEach(0..<cells, id: \.self) { index in
                Rectangle().fill(index < lit ? PublicColor.lampGreen : BuildStyle.meterUnlit).frame(maxWidth: .infinity)
            }
        }
        .frame(height: 12)
        .padding(EdgeInsets(top: 6, leading: 7, bottom: 6, trailing: 7))
        .background { PublicSurface.well(radius: 10).equatable() }
        .accessibilityHidden(true)
    }
}

struct BuildDiscMark: View {
    let set: String?
    let slot: DiscSlot
    var size: CGFloat = 52
    var rarity: PublicRarity? = .s

    var body: some View {
        ZStack(alignment: .bottom) {
            if let set { AgentsDiscGlyph(set: set, size: size * 0.73) }
            if let rarity { RarityLine(rarity) }
        }
        .frame(width: size, height: size)
        .background { PublicSurface.well(radius: size / 2).equatable() }
        .clipShape(Circle())
        .overlay(alignment: .bottomTrailing) {
            Text("\(slot.rawValue)")
                .publicText(PublicTextStyle(11, .bold, expanded: true, maxScale: 1))
                .frame(width: 20, height: 20)
                .background(LinearGradient(colors: [AgentsStyle.buildWellTop, AgentsStyle.buildWellBottom], startPoint: .top,
                                           endPoint: .bottom), in: Circle())
                .overlay { Circle().strokeBorder(PublicColor.black, lineWidth: 1) }
                .offset(x: 4, y: 4)
        }
        .accessibilityHidden(true)
    }
}

struct BuildWeakestCard: View {
    let weakest: BuildBoard.Weakest
    var setName: String?

    var body: some View {
        HStack(spacing: 12) {
            BuildDiscMark(set: setName ?? BuildFormat.statName(weakest.main), slot: weakest.slot)
            VStack(alignment: .leading, spacing: 2) {
                Text("Weakest slot · slot \(weakest.slot.rawValue)").publicText(BuildStyle.labelStrong)
                Text(BuildOverviewWords.weakestTitle(weakest)).publicText(BuildStyle.title).lineLimit(1)
                Text("\(BuildFormat.mainName(weakest.main)) · \(BuildFormat.rolls(weakest.effectiveRolls)) of \(BuildFormat.rolls(weakest.ceiling)) eff. rolls")
                    .publicText(BuildStyle.body).lineLimit(1)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 1) {
                Text("+\(BuildFormat.rolls(weakest.headroom))").publicText(BuildStyle.headroom)
                Text("headroom").publicText(BuildStyle.small)
            }
        }
        .padding(EdgeInsets(top: 14, leading: 12, bottom: 14, trailing: 16))
        .background { BuildStyle.card.equatable() }
        .accessibilityElement(children: .combine)
    }
}

enum BuildOverviewWords {
    static func weakestTitle(_ weakest: BuildBoard.Weakest) -> String {
        guard let wasted = weakest.wasted, let rolls = wasted.rolls else { return "Room for better lines" }
        let name = wasted.stat == .flatHP || wasted.stat == .flatATK || wasted.stat == .flatDEF
            ? "Flat \(BuildFormat.statName(wasted.stat))" : BuildFormat.statName(wasted.stat)
        return "\(name) took \(rolls) roll\(rolls == 1 ? "" : "s")"
    }

    static func short(_ breakpoint: BuildBoard.Breakpoint) -> String {
        "\(BuildFormat.value(breakpoint.cap - breakpoint.total, percent: breakpoint.stat.isPercent)) short"
    }
}

struct BuildBreakpoints: View {
    let breakpoints: [BuildBoard.Breakpoint]

    var body: some View {
        VStack(spacing: 16) {
            ForEach(breakpoints, id: \.stat) { breakpoint in
                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(BuildFormat.mainName(breakpoint.stat)).publicText(BuildStyle.rowTitle)
                        Spacer(minLength: 8)
                        PublicFigure(BuildFormat.value(breakpoint.total, percent: breakpoint.stat.isPercent),
                                     unit: " / \(BuildFormat.value(breakpoint.cap, percent: breakpoint.stat.isPercent))",
                                     style: BuildStyle.breakpointFigure.colored(breakpoint.reached ? PublicColor.text : PublicColor.amber),
                                     unitStyle: BuildStyle.label)
                    }
                    GeometryReader { box in
                        Capsule().fill(BuildStyle.barGround)
                            .overlay(alignment: .leading) {
                                Capsule()
                                    .fill(LinearGradient(colors: breakpoint.reached ? BuildStyle.reached : BuildStyle.short,
                                                         startPoint: .leading, endPoint: .trailing))
                                    .frame(width: box.size.width * min(1, breakpoint.total / max(breakpoint.cap, 1)))
                            }
                    }
                    .frame(height: 6)
                    if !breakpoint.reached {
                        Text(BuildOverviewWords.short(breakpoint)).publicText(BuildStyle.body)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(16)
        .background { BuildStyle.card.equatable() }
    }
}

struct BuildProgressCard: View {
    let board: BuildBoard
    let discs: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Build grade").publicText(BuildStyle.label)
            HStack(alignment: .firstTextBaseline) {
                Text(discs == 0 ? "—" : "Ungraded").publicText(PublicTextStyle(22, .bold, color: PublicColor.detail))
                Spacer()
                Text("\(discs) of 6 discs").publicText(BuildStyle.label)
            }
            BuildCells(lit: discs, of: 6, height: 10, unlit: BuildStyle.meterUnlit)
                .padding(EdgeInsets(top: 6, leading: 7, bottom: 6, trailing: 7))
                .background { PublicSurface.well(radius: 10).equatable() }
            Text(BuildOverviewWords.progress(board, discs: discs)).publicText(BuildStyle.body)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .background { BuildStyle.card.equatable() }
    }
}

extension BuildOverviewWords {
    static func progress(_ board: BuildBoard, discs: Int) -> String {
        if discs == 0 {
            return "Grades appear once \(board.agent.name) has discs on. Until then the kit below shows what to aim for."
        }
        var words = "The full grade shows once all six slots are filled."
        if let short = board.fourPieceShort {
            let count = ["", "One more", "Two more", "Three more"][min(short.needs, 3)]
            words += " \(count) \(short.name) disc\(short.needs == 1 ? "" : "s") turn\(short.needs == 1 ? "s" : "") on the 4-piece bonus."
        }
        return words
    }
}

struct BuildUngradedCard: View {
    let board: BuildBoard

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("HoYoLAB · ungraded").publicText(BuildStyle.title)
            Text("One disc's values don't match HoYoLAB's roll steps, so its rolls can't be counted. Put \(board.agent.name) in your in-game showcase to grade from exact rolls.")
                .publicText(BuildStyle.body)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { BuildStyle.card.equatable() }
    }
}

struct BuildSuggestedCard: View {
    let board: BuildBoard

    var body: some View {
        if let suggested = board.suggested {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Suggested build").publicText(PublicTextStyle(17, .bold))
                    Spacer()
                    if let role = board.roleClass { Text(role.displayName).publicText(BuildStyle.label) }
                }
                VStack(spacing: 0) {
                    let sets = [suggested.fourPiece.map { "4pc \($0)" }, suggested.twoPiece.map { "2pc \($0)" }].compactMap { $0 }
                    if !sets.isEmpty { row("Sets", sets.joined(separator: " · ")) }
                    if !suggested.mains.isEmpty { row("Slots 4 · 5 · 6", BuildFormat.slots(suggested.mains)) }
                    if !suggested.substats.isEmpty {
                        row("Substats", suggested.substats.map(BuildFormat.statName).joined(separator: ", "))
                    }
                }
                .background { PublicSurface.well(radius: 14).equatable() }
            }
            .padding(14)
            .background { BuildStyle.card.equatable() }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title).publicText(BuildStyle.body)
            Spacer(minLength: 8)
            Text(value).publicText(PublicTextStyle(14, .semibold)).multilineTextAlignment(.trailing)
        }
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
        .overlay(alignment: .bottom) { BuildStyle.hairline.frame(height: 1).padding(.leading, 12) }
    }
}
