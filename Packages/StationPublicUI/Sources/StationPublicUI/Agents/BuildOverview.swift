import StationCore
import StationDesignKit
import SwiftUI

struct BuildOverview: View {
    let board: BuildBoard
    let region: ServerRegion
    let height: CGFloat
    let onEngine: () -> Void
    let onSkills: () -> Void
    let onStats: () -> Void
    let onWeakest: (DiscSlot) -> Void

    var body: some View {
        switch board.state {
        case .graded, .support:
            VStack(alignment: .leading, spacing: 6) {
                if let support = board.agent.support {
                    SupportHeader(progress: support)
                } else if let report = board.report {
                    BuildGradeCard(board: board, report: report, region: region)
                }
                BuildReadinessRow(board: board, engine: onEngine, skills: onSkills)
                    .padding(.top, 2)
                if board.weakest != nil || board.agent.support != nil || hasStatGoals {
                    StationHairline().padding(.vertical, 2)
                }
                actions
            }
            .frame(minHeight: max(0, height - 30), alignment: .topLeading)
        case .unbuilt(let discs):
            BuildProgress(board: board, discs: discs)
            if board.suggested != nil { StationHairline() }
            BuildSuggested(board: board)
        case .ungraded:
            BuildUngraded(board: board)
        case .kit:
            BuildSuggested(board: board)
        case .noProfile:
            Text("No grading profile yet.").publicText(BuildStyle.body)
        }
    }

    private var hasStatGoals: Bool {
        !board.kitTargets.isEmpty || board.critRecommendation != nil || board.agent.support?.missingStats.isEmpty == false
    }

    @ViewBuilder private var actions: some View {
        if let support = board.agent.support {
            SupportSkillMenu(agent: board.agent.id, progress: support, mindscape: board.build?.mindscape ?? 0)
        }
        if let weakest = board.weakest {
            Button { onWeakest(weakest.slot) } label: {
                BuildWeakestCard(weakest: weakest)
            }
            .buttonStyle(AgentsPressStyle())
        }
        if hasStatGoals {
            Button(action: onStats) {
                HStack(spacing: 10) {
                    let missing = board.stats.filter { stat in
                        switch stat.detail {
                        case .kit(let targets): targets.contains { !$0.isMet }
                        case .recommendation(_, let gap): gap > 0
                        default: false
                        }
                    }
                    let unavailable = board.agent.support?.missingStats ?? []
                    let met = missing.isEmpty && unavailable.isEmpty
                    Image(systemName: met ? "checkmark.circle.fill" : "scope")
                        .foregroundStyle(met ? PublicColor.up : PublicColor.figureDim)
                        .frame(width: 30)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(met ? "Stat goals met" : "Stat goals")
                            .publicText(PublicTextStyle(14, .semibold))
                        if !met {
                            Text(unavailable.isEmpty ? missing.map { BuildFormat.mainName($0.id) }.joined(separator: " · ")
                                 : "Missing stat data")
                                .publicText(BuildStyle.small, color: PublicColor.figureDim)
                        }
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").publicText(BuildStyle.small)
                }
                .multilineTextAlignment(.leading)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(AgentsPressStyle())
            .accessibilityHint("Shows targets in Stats")
        }
    }
}

struct BuildGradeCard: View {
    let board: BuildBoard
    let report: BuildGrade.Report
    let region: ServerRegion

    @State private var showingGrade = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("BUILD GRADE · \(report.roleClass.displayName.uppercased())")
                    .publicText(PublicTextStyle(10, .semibold, tracking: 0.07, color: PublicColor.muted))
                Spacer(minLength: 4)
                Button { showingGrade = true } label: {
                    Image(systemName: "questionmark.circle")
                        .fixedPublicFont(.symbol(18, .medium))
                        .foregroundStyle(PublicColor.figureDim)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(AgentsPressStyle(haptic: PublicHaptics.selection))
                .accessibilityLabel("How this grade is calculated")
                .accessibilityIdentifier("build.grade.help")
                .padding(-12)
            }
            .padding(.horizontal, 2)
            HStack(alignment: .bottom) {
                GradeLetters(text: report.tier.rawValue, size: report.tier == .zero ? 42 : 52, lift: 3)
                    .minimumScaleFactor(0.65)
                    .frame(height: 52)
                Spacer(minLength: 6)
                if let dock = board.dock {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("4-piece cap").publicText(BuildStyle.rowTitle, color: PublicColor.amber)
                        Text("\(dock.from.rawValue) → \(dock.to.rawValue)").publicText(BuildStyle.small)
                    }
                } else if let since = board.visibleChange {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(BuildFormat.delta(since.delta))
                            .publicText(AgentSheetStyle.tier(22), color: AgentSheetStyle.delta(since.delta))
                        Text("since \(EventsFormat(region: region).day(since.since))")
                            .publicText(BuildStyle.small)
                    }
                } else if let rolls = report.rollsToNextTier, rolls > 0,
                          let next = BuildGrade.Tier.allCases.first(where: { $0 > report.tier }) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(AgentsFormat.rolls(rolls)) to \(next.rawValue)").publicText(AgentSheetStyle.tier(19)).minimumScaleFactor(0.72)
                        Text("Effective rolls").publicText(BuildStyle.small)
                    }
                }
            }
            .lineLimit(1)
            GradeMeter(report: report)
        }
        .sheet(isPresented: $showingGrade) {
            BuildGradeExplanation(board: board, report: report)
        }
    }
}

struct BuildWeakestCard: View {
    let weakest: BuildBoard.Weakest

    var body: some View {
        HStack(spacing: 10) {
            Text("\(weakest.slot.rawValue)").accessibilityLabel("Slot \(weakest.slot.rawValue)").publicText(AgentSheetStyle.tier(14), color: PublicColor.figureDim)
                .frame(width: 30, height: 30)
                .publicSurface(AgentSheetStyle.slot(15))
                .overlay { Circle().strokeBorder(PublicColor.figureDim, lineWidth: 1.5) }
            VStack(alignment: .leading, spacing: 3) {
                Text("Weakest · \(BuildFormat.mainName(weakest.main))").publicText(PublicTextStyle(14, .semibold))
                Text(BuildOverviewWords.weakestTitle(weakest)).publicText(BuildStyle.small)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 2)
            VStack(alignment: .trailing, spacing: 2) {
                Text("+\(BuildFormat.rolls(weakest.headroom))").publicText(AgentSheetStyle.tier(15), color: PublicColor.figureDim)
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

    static func dock(_ dock: BuildBoard.Dock) -> String {
        let sets = dock.preferred.joined(separator: " or ")
        let target = sets.isEmpty ? "a 4-piece set" : "4 pieces of \(sets)"
        return "Equip \(target) to remove the grade cap."
    }

    static func dockShort(_ dock: BuildBoard.Dock) -> String { "4pc dock · \(dock.from.rawValue) → \(dock.to.rawValue)" }
}

struct BuildProgress: View {
    let board: BuildBoard
    let discs: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Drive Discs").publicText(BuildStyle.title).accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(discs) / 6").publicText(AgentSheetStyle.tier(16), color: PublicColor.figureDim)
            }
            BuildCells(lit: discs, of: 6, height: 10, unlit: BuildStyle.meterUnlit)
                .padding(EdgeInsets(top: 6, leading: 7, bottom: 6, trailing: 7))
                .publicSurface(.well(radius: 10))
            Text(BuildOverviewWords.progress(board)).publicText(BuildStyle.body)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension BuildOverviewWords {
    static func progress(_ board: BuildBoard) -> String {
        var words = "Equip 6 discs to grade \(board.agent.name)."
        if let short = board.fourPieceShort {
            let count = ["", "One more", "Two more", "Three more"][min(short.needs, 3)]
            words += " \(count) \(short.name) disc\(short.needs == 1 ? "" : "s") turn\(short.needs == 1 ? "s" : "") on the 4-piece bonus."
        }
        return words
    }
}

struct BuildUngraded: View {
    let board: BuildBoard

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("HoYoLAB · ungraded").publicText(BuildStyle.title)
            Text("A disc’s values don’t match HoYoLAB roll steps. Add \(board.agent.name) to your showcase for exact rolls.")
                .publicText(BuildStyle.body)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct BuildSuggested: View {
    let board: BuildBoard

    var body: some View {
        if let suggested = board.suggested {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Suggested build").publicText(BuildStyle.title).accessibilityAddTraits(.isHeader)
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
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title).publicText(BuildStyle.body).fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 8)
            Text(value).publicText(PublicTextStyle(14, .semibold)).multilineTextAlignment(.trailing)
        }
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
    }
}
