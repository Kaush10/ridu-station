import StationCore
import StationDesignKit
import SwiftUI

struct BuildGradeExplanation: View {
    let board: BuildBoard
    let report: BuildGrade.Report

    var body: some View {
        StationDrawer(.heroPeek, spacing: 18) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(board.agent.name).publicText(BuildStyle.sectionTitle)
                        Text(BuildFormat.precision(report.precision)).publicText(BuildStyle.body)
                    }
                    Spacer()
                    GradeLetters(text: report.tier.rawValue, size: 30, lift: 2)
                }
                VStack(spacing: 12) {
                    HStack(alignment: .bottom, spacing: 8) {
                        ForEach(report.slots.sorted { $0.slot.rawValue < $1.slot.rawValue }, id: \.slot) { slot in
                            column(slot)
                        }
                    }
                    StationHairline()
                    line("Effective rolls", "\(BuildFormat.rolls(report.effectiveRolls)) / \(BuildFormat.rolls(report.calibratedCeiling))")
                    ForEach(Array(report.adjustments.enumerated()), id: \.offset) { _, adjustment in
                        if adjustment.effectiveRolls != 0 {
                            line(label(adjustment), BuildFormat.delta(adjustment.effectiveRolls))
                        }
                    }
                    if report.kitFloorApplied || report.fourPieceDocked {
                        line("Disc score", report.discScore.formatted(.percent.precision(.fractionLength(1))))
                    }
                    if report.kitFloorApplied { line("Stat goals", "Grade floor applied") }
                    if let dock = board.dock { line("4-piece cap", "\(dock.from.rawValue) → \(dock.to.rawValue)") }
                }
                .padding(14)
                .publicSurface(AgentSheetStyle.lcd(18))
                GradeMeter(report: report)
                Text("Each bar shows how many useful rolls a disc earned against its best possible roll total. Stats are weighted for \(board.agent.name).")
                    .publicText(BuildStyle.body).fixedSize(horizontal: false, vertical: true)
            }
            .stationHero()
            VStack(alignment: .leading, spacing: 12) {
                Text("Grade thresholds").publicText(BuildStyle.title)
                HStack {
                    ForEach(BuildGrade.Tier.allCases, id: \.self) { tier in
                        VStack(spacing: 4) {
                            GradeLetters(text: tier.rawValue, size: 12)
                            Text(tier.minimumScore, format: .percent).publicText(BuildStyle.small)
                        }.frame(maxWidth: .infinity)
                    }
                }.lineLimit(1).minimumScaleFactor(0.72)
                Text("The ceiling assumes four eligible starting stats and five ideal upgrades on each disc. Overcapped stats can lose credit. Main stats and the 2-piece bonus adjust the total before it’s divided by the ceiling.")
                if let dock = board.dock {
                    Text(BuildOverviewWords.dock(dock, agent: board.agent.name))
                } else {
                    Text("Meeting stat goals can raise the grade floor. A missing or unsuitable 4-piece set can cap the grade.")
                }
                StationHairline()
                Text("Outside the grade").publicText(BuildStyle.title)
                Text("W-Engine · Built at level 60 with a matching specialty. A level 60 signature counts as maxed at any refinement.")
                Text("Skills · Built at Core F with two skills at level 10. Maxed at Core F with all five at level 12. Mindscape bonuses are excluded.")
            }.publicText(BuildStyle.body)
        }
    }

    private func column(_ slot: BuildGrade.Slot) -> some View {
        let fraction = min(1, max(0, slot.effectiveRolls / max(0.01, slot.calibratedCeiling)))
        return VStack(spacing: 6) {
            Text(BuildFormat.rolls(slot.effectiveRolls)).publicText(PublicTextStyle(12, .bold, tabular: true))
            ZStack(alignment: .bottom) {
                Capsule().fill(BuildStyle.meterUnlit)
                Capsule().fill(report.tier.ink).frame(height: 64 * fraction)
            }
            .frame(width: 10, height: 64)
            Text("D\(slot.slot.rawValue)").publicText(BuildStyle.small)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Disc \(slot.slot.rawValue), \(BuildFormat.rolls(slot.effectiveRolls)) of \(BuildFormat.rolls(slot.calibratedCeiling)) effective rolls")
    }

    private func label(_ adjustment: BuildGrade.Adjustment) -> String {
        switch adjustment.reason {
        case .mainStat(let slot, _, _): "Disc \(slot.rawValue) main stat"
        case .twoPiece: "2-piece bonus"
        case .fourPiece: "4-piece bonus"
        }
    }

    private func line(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).publicText(BuildStyle.body)
            Spacer(minLength: 4)
            Text(value).publicText(PublicTextStyle(14, .semibold, tabular: true))
        }
    }
}
