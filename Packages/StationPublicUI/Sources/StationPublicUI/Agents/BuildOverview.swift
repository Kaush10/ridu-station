import StationCore
import StationDesignKit
import SwiftUI

struct BuildOverview: View {
    let board: BuildBoard
    let region: ServerRegion
    let morph: Namespace.ID
    let onHistory: () -> Void
    let onWeakest: (DiscSlot) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        switch board.state {
        case .graded(let report):
            BuildGradeCard(board: board, report: report, region: region, onHistory: onHistory)
                .modifier(BuildGeometry(id: "grade", namespace: morph, reduceMotion: reduceMotion))
            if let weakest = board.weakest {
                Button { onWeakest(weakest.slot) } label: {
                    BuildWeakestCard(weakest: weakest)
                }
                .buttonStyle(AgentsPressStyle())
            }
            if !board.breakpoints.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    StationHairline()
                    Text("STAT BREAKPOINTS").publicText(PublicType.kicker)
                    ForEach(board.breakpoints, id: \.stat) { target in
                        HStack {
                            Text(BuildFormat.mainName(target.stat)).publicText(BuildStyle.rowTitle)
                            Spacer(minLength: 4)
                            Text("\(BuildFormat.value(target.current, stat: target.stat)) / \(BuildFormat.whole(StatAmount(target.stat, target.target)))")
                                .publicText(BuildStyle.labelStrong)
                        }
                        BuildBreakpointMeter(target: target, filled: true, height: 6)
                    }
                }
                .padding(.horizontal, 2)
            }
            if !report.kitTargets.isEmpty {
                BuildSectionHeader(title: "Kit targets", trailing: BuildOverviewWords.kitTally(report.kitTargets))
                BuildKitTargets(targets: report.kitTargets,
                                floor: report.kitFloorApplied
                                    ? BuildOverviewWords.kitFloor(from: BuildGrade.Tier(score: report.discScore), to: report.undockedTier)
                                    : nil)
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
    let onHistory: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("BUILD GRADE · \(report.roleClass.displayName.uppercased())")
                    .publicText(PublicTextStyle(10, .semibold, tracking: 0.07, color: PublicColor.muted))
                Spacer(minLength: 6)
                Text(BuildFormat.precision(report.precision)).publicText(BuildStyle.small)
            }
            .padding(.horizontal, 2)
            HStack(alignment: .bottom) {
                Text(report.tier.rawValue)
                    .publicChromeText(.satin, font: .text(64, .heavy, expanded: true), figure: report.tier.rawValue,
                                      keyline: 0, lift: 3)
                    .frame(height: 64)
                Spacer(minLength: 6)
                if let since = board.visibleChange {
                    Button(action: onHistory) {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(BuildFormat.delta(since.delta))
                                .publicText(AgentSheetStyle.tier(22), color: AgentSheetStyle.delta(since.delta))
                            Label("since \(EventsFormat(region: region).day(since.since))", systemImage: "chevron.right")
                                .labelStyle(.titleAndIcon)
                                .publicText(BuildStyle.small)
                        }
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(AgentsPressStyle())
                    .accessibilityHint("Opens build history")
                } else if let rolls = report.rollsToNextTier, rolls > 0,
                          let next = BuildGrade.Tier.allCases.first(where: { $0 > report.tier }) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(AgentsFormat.rolls(rolls)) to \(next.rawValue)").publicText(AgentSheetStyle.tier(20))
                        Text("Effective rolls").publicText(BuildStyle.small)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .firstTextBaseline) {
                    AgentSheetLCDFigure(text: "\(BuildFormat.rolls(report.effectiveRolls)) / \(GradingFormat.oneDecimal(report.calibratedCeiling))",
                                        size: 13)
                    Spacer(minLength: 6)
                    Text("EFF. ROLLS · CEILING")
                        .publicText(PublicTextStyle(9, .semibold, tracking: 0.06, color: AgentSheetStyle.lcdHead))
                }
                BuildRollMeter(fraction: report.effectiveRolls / max(report.calibratedCeiling, 1))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .publicSurface(AgentSheetStyle.lcd(14))
            if let dock = board.dock {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("4-piece dock").publicText(BuildStyle.labelStrong, color: PublicColor.amber)
                        Spacer(minLength: 8)
                        Text("\(dock.from.rawValue) → \(dock.to.rawValue)").publicText(BuildStyle.dockFigure)
                    }
                    Text(BuildOverviewWords.dock(dock, agent: board.agent.name)).publicText(BuildStyle.body)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .publicSurface(.well(radius: 14))
            }
        }
    }
}

struct BuildRollMeter: View {
    let fraction: Double
    @State private var filled = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            cells(BuildStyle.meterUnlit)
                .overlay(alignment: .leading) {
                    cells(PublicColor.lampGreen)
                        .frame(width: geometry.size.width)
                        .frame(width: geometry.size.width * (filled || reduceMotion ? min(1, max(0, fraction)) : 0),
                               alignment: .leading)
                        .clipped()
                }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
        .task {
            guard !filled else { return }
            await Task.yield()
            guard !Task.isCancelled else { return }
            withAnimation(PublicMotion.unlessReduced(PublicMotion.fill, reduceMotion)) { filled = true }
        }
    }

    private func cells(_ color: Color) -> some View {
        HStack(spacing: 2) {
            ForEach(0..<50, id: \.self) { _ in
                Rectangle().fill(color).frame(maxWidth: .infinity)
            }
        }
    }
}

struct BuildWeakestCard: View {
    let weakest: BuildBoard.Weakest

    var body: some View {
        HStack(spacing: 12) {
            Text("\(weakest.slot.rawValue)").accessibilityLabel("Slot \(weakest.slot.rawValue)").publicText(AgentSheetStyle.tier(14), color: PublicColor.amber)
                .frame(width: 34, height: 34)
                .publicSurface(AgentSheetStyle.slot(17))
                .overlay { Circle().strokeBorder(PublicColor.amber, lineWidth: 1.5) }
            VStack(alignment: .leading, spacing: 3) {
                Text("Weakest · \(BuildFormat.mainName(weakest.main))").publicText(BuildStyle.rowTitle)
                Text(BuildOverviewWords.weakestTitle(weakest)).publicText(BuildStyle.small)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 2)
            VStack(alignment: .trailing, spacing: 2) {
                Text("+\(BuildFormat.rolls(weakest.headroom))").publicText(AgentSheetStyle.tier(17), color: PublicColor.amber)
                Text("HEADROOM").publicText(PublicTextStyle(9, .semibold, tracking: 0.06, color: PublicColor.muted))
            }
        }
        .padding(.horizontal, 2)
        .frame(minHeight: 44)
        .contentShape(.rect)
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

    static func kitFigure(_ target: BuildGrade.KitTarget) -> (figure: String, unit: String) {
        (BuildFormat.value(target.current, stat: target.stat),
         " / \(BuildFormat.value(target.target, stat: target.stat)) \(BuildFormat.mainName(target.stat))")
    }

    static func kitStatus(_ target: BuildGrade.KitTarget) -> String {
        guard target.isMet else { return "\(BuildFormat.value(target.remaining, stat: target.stat)) short" }
        return target.requirement.aboveTargetCredit != nil ? "Cap reached" : "Met"
    }

    static func kitTally(_ targets: [BuildGrade.KitTarget]) -> String {
        "\(targets.filter(\.isMet).count) of \(targets.count) met"
    }

    static func kitFloor(from: BuildGrade.Tier, to: BuildGrade.Tier) -> String? {
        from == to ? nil : "Met kit targets lift \(from.rawValue) rolls to \(to.rawValue)."
    }

    static func dock(_ dock: BuildBoard.Dock, agent: String) -> String {
        var words = "Rolls earn \(dock.from.rawValue), but "
        switch dock.fit {
        case .missing: words += "no 4-piece set is on"
        default: words += "4pc \(dock.equipped ?? "the 4-piece set worn") isn’t one of \(agent)’s sets"
        }
        words += ", so the grade caps at \(dock.to.rawValue)."
        if !dock.preferred.isEmpty { words += " Wear 4pc \(dock.preferred.joined(separator: " or ")) to lift the cap." }
        return words
    }

    static func dockShort(_ dock: BuildBoard.Dock) -> String { "4pc dock · \(dock.from.rawValue) → \(dock.to.rawValue)" }
}

struct BuildKitTargets: View {
    let targets: [BuildGrade.KitTarget]
    let floor: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(targets, id: \.self) { target in
                let copy = BuildOverviewWords.kitFigure(target)
                VStack(alignment: .leading, spacing: 7) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(BuildFormat.mainName(target.stat)).publicText(BuildStyle.rowTitle)
                        Spacer(minLength: 8)
                        PublicFigure(copy.figure, unit: copy.unit, style: BuildStyle.breakpointFigure.colored(PublicColor.text),
                                     unitStyle: BuildStyle.label)
                    }
                    GeometryReader { box in
                        Capsule().fill(BuildStyle.barGround)
                            .overlay(alignment: .leading) {
                                Capsule()
                                    .fill(LinearGradient(colors: target.isMet ? BuildStyle.reached : BuildStyle.short,
                                                         startPoint: .leading, endPoint: .trailing))
                                    .frame(width: box.size.width * min(1, max(0, target.progress)))
                            }
                    }
                    .frame(height: 6)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(target.reason).publicText(BuildStyle.body).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        if target.isMet {
                            Text("\(Image(systemName: "checkmark")) \(BuildOverviewWords.kitStatus(target))")
                                .publicText(BuildStyle.labelStrong, color: PublicColor.up).fixedSize()
                        } else {
                            Text(BuildOverviewWords.kitStatus(target)).publicText(BuildStyle.labelStrong, color: PublicColor.amber)
                                .fixedSize()
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            }
            if let floor { Text(floor).publicText(BuildStyle.small).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(BuildStyle.card)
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
                .publicSurface(.well(radius: 10))
            Text(BuildOverviewWords.progress(board, discs: discs)).publicText(BuildStyle.body)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .publicSurface(BuildStyle.card)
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
        .publicSurface(BuildStyle.card)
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
                .publicSurface(.well(radius: 14))
            }
            .padding(14)
            .publicSurface(BuildStyle.card)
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
