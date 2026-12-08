import StationCore
import StationDesignKit
import SwiftUI

struct BuildStats: View {
    let board: BuildBoard
    var isReading = false

    var body: some View {
        let columns = board.statColumns
        if !columns.left.isEmpty || !columns.right.isEmpty {
            let shown = columns.left + columns.right
            BuildSectionHeader(title: "Stats", trailing: shown.contains { board.coreStats.contains($0.stat) } ? "Core stats" : nil,
                               trailingColor: AgentsStyle.gold)
            HStack(alignment: .top, spacing: 12) {
                column(columns.left)
                BuildStyle.hairline.frame(width: 1)
                VStack(alignment: .leading, spacing: 10) {
                    column(columns.right)
                    Text("Outside combat, no team buffs").publicText(BuildStyle.small).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .padding(14)
            .background { PublicSurface.instrumentWell(radius: 16).equatable() }
        }
        if let skills = board.build?.skills, !skills.isEmpty {
            BuildSectionHeader(title: "Skills")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(BuildBoard.skillOrder, id: \.self) { kind in
                    if let level = skills[kind] { skill(kind, level: level) }
                }
            }
            .padding(10)
            .publicSurface(BuildStyle.card)
        }
        if board.build == nil {
            Text(isReading ? "Reading \(board.agent.name)’s build…"
                           : "Stats and skills show once \(board.agent.name)’s build is read.")
                .publicText(BuildStyle.body)
        }
    }

    private func column(_ stats: [StatAmount]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(stats, id: \.stat) { stat in
                HStack(alignment: .firstTextBaseline) {
                    Text(BuildFormat.mainName(stat.stat))
                        .publicText(board.coreStats.contains(stat.stat) ? BuildStyle.coreStatName : BuildStyle.statName).lineLimit(1)
                    Spacer(minLength: 6)
                    Text(BuildFormat.amount(stat)).publicText(BuildStyle.statValue).lineLimit(1).minimumScaleFactor(0.7)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func skill(_ kind: SkillKind, level: Int) -> some View {
        let core = kind == .core
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(BuildFormat.skill(kind)).publicText(PublicTextStyle(15, maxScale: 1.3))
                Spacer(minLength: 4)
                Text(core ? BuildFormat.core(level) : "\(level)").publicText(BuildStyle.statValue)
            }
            BuildCells(lit: core ? max(0, level - 1) : level, of: core ? 6 : 12, height: 8)
        }
        .padding(10)
        .publicSurface(.well(radius: 14))
        .accessibilityElement(children: .combine)
    }
}
