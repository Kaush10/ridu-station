import StationCore
import StationDesignKit
import SwiftUI

struct CompareSheet: View {
    let agents: [AgentID]
    @Environment(PublicStation.self) private var station

    var body: some View {
        StationDrawer(.workspace) {
            StationDrawerHeader("Compare")
            if let board = CompareBoard(station.inputs, agents: agents) {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(Array(board.columns.enumerated()), id: \.element.id) { index, column in
                        CompareCard(column: column, compact: board.columns.count > 2,
                                    leads: board.best(board.columns.map { $0.agent.report?.score }) == index)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 12) {
                    CompareStats(board: board)
                    if board.stats.contains(where: { stat in board.columns.contains { CompareWords.core($0, stat) } }) {
                        Text("Gold marks each agent’s core stats.").publicText(CompareStyle.footnote).padding(.horizontal, 4)
                    }
                    CompareSlots(board: board)
                    ForEach(board.penalties, id: \.self) { penalty in
                        Text(CompareWords.penalty(penalty)).publicText(CompareStyle.footnote)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 4)
                    }
                }
                .padding(12)
                .publicSurface(BuildStyle.card)
            } else {
                Text("Pick two to four agents to compare.").publicText(BuildStyle.body)
            }
        }
    }
}

struct CompareCard: View {
    let column: CompareBoard.Column
    let compact: Bool
    let leads: Bool

    var body: some View {
        let agent = column.agent
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .bottom) {
                AgentsPortrait(name: agent.name, art: agent.art, attribute: agent.attribute, radius: 16, depth: .hero,
                               focus: UnitPoint(x: 0.5, y: 0.15), monogram: compact ? 40 : 64)
                if let rarity = AgentsStyle.rarity(agent.rarity) { RarityLine(rarity).clipShape(.rect(cornerRadius: 16)) }
            }
            .frame(height: compact ? 132 : 196)
            .overlay(alignment: .topLeading) {
                AgentsAttributeMark(attribute: agent.attribute, sub: agent.subAttribute, size: 14).padding(8)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(agent.name)
                    .publicText(PublicTextStyle(compact ? 18 : 24, .bold, maxScale: 1.2))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(CompareWords.detail(column)).stationDisplayStamp()
            }
            .padding(.horizontal, 6)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if let report = agent.report {
                    Text(report.tier.rawValue)
                        .publicText(CompareStyle.tier.colored(report.tier == .zero ? AgentsStyle.gold : leads ? PublicColor.text : CompareStyle.trailing))
                    if !compact {
                        Text("\(BuildFormat.rolls(report.effectiveRolls)) / \(GradingFormat.oneDecimal(report.calibratedCeiling))")
                            .publicText(CompareStyle.tierRolls.colored(leads ? PublicColor.text : CompareStyle.trailing))
                    }
                } else {
                    Text(agent.isBuilt ? "Ungraded" : "Unbuilt").publicText(CompareStyle.detail)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 6)
        }
        .padding(EdgeInsets(top: 8, leading: 8, bottom: 14, trailing: 8))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { BuildStyle.card.equatable() }
        .accessibilityElement(children: .combine)
    }
}

struct CompareStats: View {
    let board: CompareBoard

    var body: some View {
        VStack(spacing: 0) {
            let rows = self.rows
            ForEach(Array(rows.enumerated()), id: \.element.title) { index, row in
                line(row).overlay(alignment: .bottom) {
                    if index < rows.count - 1 { HistoryStyle.hairline.frame(height: 1) }
                }
            }
        }
        .padding(.vertical, 2)
        .padding(.horizontal, 12)
        .background { HistoryStyle.well.equatable() }
    }

    private struct Row {
        let title: String
        let values: [Double?]
        let labels: [String]
        let core: [Bool]
    }

    private var rows: [Row] {
        let rolls = board.columns.map { $0.agent.report?.effectiveRolls }
        var rows = [Row(title: "Eff. rolls", values: rolls, labels: board.columns.map { column in
            column.agent.report.map { "\(BuildFormat.rolls($0.effectiveRolls)) / \(GradingFormat.oneDecimal($0.calibratedCeiling))" } ?? "–"
        }, core: board.columns.map { _ in false })]
        for stat in board.stats {
            let values = board.columns.map { $0.stats?[stat] }
            rows.append(Row(title: BuildFormat.statName(stat), values: values,
                            labels: values.map { $0.map { BuildFormat.value($0, stat: stat) } ?? "–" },
                            core: board.columns.map { CompareWords.core($0, stat) }))
        }
        return rows
    }

    @ViewBuilder
    private func line(_ row: Row) -> some View {
        let best = board.best(row.values)
        if board.columns.count == 2 {
            HStack(spacing: 0) {
                value(row.labels[0], best: best == 0, core: row.core[0]).frame(width: 96, alignment: .leading)
                Text(row.title).publicText(CompareStyle.rowName).lineLimit(1).frame(maxWidth: .infinity)
                value(row.labels[1], best: best == 1, core: row.core[1]).frame(width: 96, alignment: .trailing)
            }
            .frame(minHeight: 38)
            .accessibilityElement(children: .combine)
        } else {
            HStack(spacing: 4) {
                Text(row.title).publicText(CompareStyle.rowName).lineLimit(1).minimumScaleFactor(0.8)
                    .frame(width: 72, alignment: .leading)
                ForEach(row.labels.indices, id: \.self) { index in
                    value(row.labels[index], best: best == index, core: row.core[index]).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .frame(minHeight: 38)
            .accessibilityElement(children: .combine)
        }
    }

    private func value(_ label: String, best: Bool, core: Bool) -> some View {
        Text(label).publicText(best ? CompareStyle.best : CompareStyle.value, color: core ? AgentsStyle.gold : nil)
    }
}

struct CompareSlots: View {
    let board: CompareBoard

    var body: some View {
        Grid(horizontalSpacing: 0, verticalSpacing: 8) {
            GridRow {
                Text("Slot").publicText(CompareStyle.slotHead).frame(width: 58, alignment: .leading)
                ForEach(DiscSlot.allCases, id: \.self) { slot in
                    Text("\(slot.rawValue)").publicText(CompareStyle.slotHead).frame(maxWidth: .infinity)
                }
            }
            ForEach(board.columns) { column in
                GridRow {
                    Text(column.agent.name).publicText(CompareStyle.slotAgent).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(width: 58, alignment: .leading)
                    ForEach(Array(DiscSlot.allCases.enumerated()), id: \.element) { index, slot in
                        Text(column.slots[index].map(BuildFormat.rolls) ?? "–")
                            .publicText(CompareStyle.slotValue.colored(slot == column.weakest ? PublicColor.amber : CompareStyle.trailing))
                            .frame(maxWidth: .infinity)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(12)
        .background { HistoryStyle.well.equatable() }
    }
}

enum CompareWords {
    static func core(_ column: CompareBoard.Column, _ stat: StatKind) -> Bool {
        column.agent.report?.coreStats.contains(stat) ?? false
    }

    static func detail(_ column: CompareBoard.Column) -> String {
        let agent = column.agent
        let level = agent.level > 0 ? "\(agent.level)" : "–"
        return [level, "M\(agent.mindscape)", column.roleClass?.displayName ?? agent.specialty?.rawValue]
            .compactMap { $0 }.joined(separator: " · ")
    }

    static func penalty(_ penalty: CompareBoard.MainStatPenalty) -> AttributedString {
        let fit = penalty.fit == .allowed ? "is allowed, not optimal" : "is off-role"
        var text = AttributedString("\(penalty.agent) · Slot \(penalty.slot.rawValue) \(BuildFormat.statName(penalty.stat)) \(fit) ")
        var delta = AttributedString("(\(BuildFormat.delta(penalty.effectiveRolls)))")
        delta.foregroundColor = PublicColor.down
        delta.inlinePresentationIntent = .stronglyEmphasized
        text.append(delta)
        return text
    }
}

enum CompareStyle {
    static let detail = PublicTextStyle(13, color: PublicColor.detail)
    static let tier = PublicTextStyle(26, .heavy, italic: true, maxScale: 1.2)
    static let tierRolls = PublicTextStyle(17, .semibold, tabular: true, maxScale: 1.3)
    static let trailing = AgentsStyle.gradeStrong
    static let rowName = PublicTextStyle(13, color: PublicColor.muted)
    static let value = PublicTextStyle(15, tabular: true, color: PublicColor.muted, maxScale: 1.3)
    static let best = PublicTextStyle(15, .bold, tabular: true, maxScale: 1.3)
    static let slotHead = PublicTextStyle(12, color: PublicColor.muted)
    static let slotAgent = PublicTextStyle(13, .semibold, color: PublicColor.figureDim)
    static let slotValue = PublicTextStyle(14, .bold, expanded: true, tabular: true, maxScale: 1.3)
    static let footnote = PublicTextStyle(13, color: PublicColor.detail)
}
