import StationCore
import StationDesignKit
import SwiftUI

struct CompareSheet: View {
    let agents: [AgentID]
    let root: PublicRoot
    @State private var selection: [AgentID]?
    @State private var cardOpens = 0
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var selected: [AgentID] { selection ?? agents }

    var body: some View {
        let roster = AgentsBoard(station.inputs)
        StationDrawer(.workspace, spacing: 12) {
            AgentSheetKicker(text: "Compare · \(selected.count) of 4 · Best in white") {
                Menu {
                    let starred = roster.starredAgents.map(\.id)
                    if starred.count >= 2 {
                        Button("Compare Starred", systemImage: "star") {
                            selection = Array(starred.prefix(AgentsFormat.compareLimit))
                        }
                        Divider()
                    }
                    let pool = roster.agents.isEmpty ? roster.kits : roster.agents
                    ForEach(pool.filter { !selected.contains($0.id) }) { agent in
                        Button(agent.name) { selection = selected + [agent.id] }
                    }
                } label: {
                    Label("Add", systemImage: "plus")
                        .publicText(BuildStyle.rowTitle)
                        .padding(.horizontal, 8)
                        .frame(minHeight: 44)
                }
                .menuIndicator(.hidden)
                .opacity(selected.count >= AgentsFormat.compareLimit ? 0.4 : 1)
                .disabled(selected.count >= AgentsFormat.compareLimit)
            }
            if let board = CompareBoard(station.inputs, agents: selected) {
                HStack(alignment: .top, spacing: board.columns.count > 2 ? 6 : 8) {
                    ForEach(Array(board.columns.enumerated()), id: \.element.id) { index, column in
                        CompareCard(column: column, compact: board.columns.count > 2,
                                    leads: board.best(board.columns.map { $0.agent.report?.score }) == index,
                                    reading: column.agent.build == nil && station.inputs.readingBuild(column.id))
                            .contentShape(.rect)
                            .gesture(LongPressGesture().exclusively(before: TapGesture()).onEnded { action in
                                switch action {
                                case .first: drop(column.id)
                                case .second: openBuild(column.id)
                                }
                            })
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction { openBuild(column.id) }
                            .accessibilityAction(named: "Drop from comparison") { drop(column.id) }
                            .accessibilityHint("Opens the build")
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                CompareStats(board: board)
                CompareSlots(board: board)
                ForEach(board.penalties, id: \.self) { penalty in
                    HStack(alignment: .top, spacing: 7) {
                        AgentSheetDot()
                        Text(CompareWords.penalty(penalty)).publicText(CompareStyle.footnote)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 4)
                }
            } else if selected.count > 1 && station.inputs.readingRoster {
                AgentReadingRow(label: "Reading agents for comparison")
            } else {
                if let id = selected.first, let agent = roster.agent(id) ?? roster.kits.first(where: { $0.id == id }) {
                    Button("Open \(agent.name)’s build") { navigation.presentBuild(of: id, on: root) }
                        .buttonStyle(.publicKey(.metal, compact: true))
                }
                Text("Add an agent to compare builds.").publicText(BuildStyle.body)
            }
        }
        .animation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion), value: selected)
        .sensoryFeedback(PublicHaptics.selection, trigger: selected)
        .sensoryFeedback(PublicHaptics.selection, trigger: cardOpens)
    }

    private func drop(_ id: AgentID) {
        selection = selected.filter { $0 != id }
    }

    private func openBuild(_ id: AgentID) {
        cardOpens += 1
        navigation.presentBuild(of: id, on: root)
    }
}

struct CompareCard: View {
    let column: CompareBoard.Column
    let compact: Bool
    let leads: Bool
    var reading = false

    var body: some View {
        let agent = column.agent
        VStack(alignment: .leading, spacing: 7) {
            ZStack(alignment: .bottom) {
                AgentsPortrait(name: agent.name, art: agent.art, attribute: agent.attribute, radius: 12, depth: .hero,
                               focus: UnitPoint(x: 0.5, y: 0.15), monogram: compact ? 34 : 50,
                               framing: AgentArtFraming(agent.face, role: .tile))
                if let rarity = AgentsStyle.rarity(agent.rarity) { RarityLine(rarity).clipShape(.rect(cornerRadius: 16)) }
            }
            .frame(height: compact ? 84 : 150)
            .overlay(alignment: .topLeading) {
                if !compact, let rank = agent.rarity {
                    Text(rank.rawValue).publicText(PublicTextStyle(12, .black, italic: true, color: PublicColor.onLit))
                        .frame(width: 20, height: 20)
                        .background(rank == .s ? PublicColor.rankS : PublicColor.rankA, in: .rect(cornerRadius: 4))
                        .padding(6)
                }
            }
            .overlay(alignment: .topTrailing) {
                OfficialIcon(agent.attribute, sub: agent.subAttribute, size: compact ? 13 : 16).padding(6)
            }
            VStack(alignment: .leading, spacing: compact ? 1 : 5) {
                Text(agent.name)
                    .publicText(compact ? CompareStyle.compactName : PublicTextStyle(17, .bold, maxScale: 1.2))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(compact ? agent.specialty?.rawValue ?? column.roleClass?.displayName ?? "–" : CompareWords.detail(column))
                    .publicText(BuildStyle.small).lineLimit(1)
            }
            .padding(.horizontal, compact ? 3 : 6)
            HStack(alignment: .firstTextBaseline, spacing: compact ? 4 : 8) {
                if let report = agent.report {
                    Text(report.tier.rawValue)
                        .publicText((compact ? AgentSheetStyle.tier(15) : CompareStyle.tier).colored(report.tier == .zero ? AgentsStyle.gold : leads ? PublicColor.text : CompareStyle.trailing))
                    Text(compact ? BuildFormat.rolls(report.effectiveRolls)
                         : "\(BuildFormat.rolls(report.effectiveRolls)) / \(GradingFormat.oneDecimal(report.calibratedCeiling))")
                        .publicText(PublicTextStyle(compact ? 11 : 14, compact ? .regular : .semibold, tabular: true,
                                                    color: leads ? PublicColor.text : CompareStyle.trailing))
                } else if reading {
                    PublicLoadingIndicator("Reading build")
                } else {
                    Text(agent.isBuilt ? "Ungraded" : "Unbuilt").publicText(CompareStyle.detail)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, compact ? 3 : 6)
        }
        .padding(EdgeInsets(top: 5, leading: 5, bottom: 9, trailing: 5))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .publicSurface(AgentSheetStyle.card(compact ? 16 : 18))
        .accessibilityElement(children: .combine)
    }
}

struct CompareStats: View {
    let board: CompareBoard

    var body: some View {
        VStack(spacing: 0) {
            headings
            let rows = self.rows
            ForEach(Array(rows.enumerated()), id: \.element.title) { index, row in
                line(row).overlay(alignment: .bottom) {
                    if index < rows.count - 1 { HistoryStyle.hairline.frame(height: 1) }
                }
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 14)
        .publicSurface(AgentSheetStyle.frontSlab)
    }

    private var headings: some View {
        HStack(spacing: 4) {
            if board.columns.count == 2 {
                Text(board.columns[0].agent.name.uppercased()).frame(width: 96, alignment: .leading)
                Text("OUTSIDE COMBAT").frame(maxWidth: .infinity)
                Text(board.columns[1].agent.name.uppercased()).frame(width: 96, alignment: .trailing)
            } else {
                Text("STATS").frame(width: 92, alignment: .leading)
                ForEach(board.columns) { column in
                    AgentSheetAvatar(agent: column.agent).frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
        .publicText(PublicType.kicker)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .padding(.bottom, 4)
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
            column.agent.report.map { BuildFormat.rolls($0.effectiveRolls) } ?? "–"
        }, core: board.columns.map { _ in false })]
        for stat in board.stats {
            let values = board.columns.map { $0.stats?[stat] }
            let title = board.columns.count > 2 && stat == .anomalyMastery ? "Anomaly Mast." : BuildFormat.statName(stat)
            rows.append(Row(title: title, values: values,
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
            .frame(minHeight: 36)
            .accessibilityElement(children: .combine)
        } else {
            HStack(spacing: 4) {
                Text(row.title).publicText(CompareStyle.rowName).lineLimit(1).minimumScaleFactor(0.8)
                    .frame(width: 92, alignment: .leading)
                ForEach(row.labels.indices, id: \.self) { index in
                    value(row.labels[index], best: best == index, core: row.core[index]).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .frame(minHeight: 30)
            .accessibilityElement(children: .combine)
        }
    }

    private func value(_ label: String, best: Bool, core: Bool) -> some View {
        Text(label)
            .publicText(best ? CompareStyle.best : CompareStyle.value)
            .accessibilityLabel(core && label != "–" ? "\(label), core stat" : label)
    }
}

struct CompareSlots: View {
    let board: CompareBoard

    var body: some View {
        Grid(horizontalSpacing: 0, verticalSpacing: 8) {
            GridRow {
                Text("SLOT").publicText(CompareStyle.slotHead).frame(width: 88, alignment: .leading)
                ForEach(DiscSlot.allCases, id: \.self) { slot in
                    Text("\(slot.rawValue)").publicText(CompareStyle.slotHead).frame(maxWidth: .infinity)
                }
            }
            ForEach(board.columns) { column in
                GridRow {
                    Text(CompareWords.slotName(column.agent.name, compact: board.columns.count > 2)).publicText(CompareStyle.slotAgent).lineLimit(1).minimumScaleFactor(0.7)
                        .frame(width: 88, alignment: .leading)
                    ForEach(Array(DiscSlot.allCases.enumerated()), id: \.element) { index, slot in
                        AgentSheetLCDFigure(text: column.slots[index].map(BuildFormat.rolls) ?? "–",
                                            amber: slot == column.weakest, size: 12)
                            .opacity(column.slots[index] == nil ? 0.45 : 1)
                            .frame(maxWidth: .infinity)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(12)
        .publicSurface(AgentSheetStyle.lcd(14))
    }
}

enum CompareWords {
    static func slotName(_ name: String, compact: Bool) -> String {
        guard compact, name == "Ye Shunguang" else { return name.uppercased() }
        return "YE S."
    }

    static func core(_ column: CompareBoard.Column, _ stat: StatKind) -> Bool {
        column.agent.report?.coreStats.contains(stat) ?? false
    }

    static func detail(_ column: CompareBoard.Column) -> String {
        let agent = column.agent
        let level = agent.level > 0 ? "\(agent.level)" : "–"
        return [level, "M\(agent.mindscape)", agent.specialty?.rawValue ?? column.roleClass?.displayName]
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
    static let compactName = PublicTextStyle(11, .semibold, tracking: -0.01, maxScale: 1.2)
    static let detail = PublicTextStyle(13, color: PublicColor.detail)
    static let tier = PublicTextStyle(26, .heavy, italic: true, maxScale: 1.2)
    static let trailing = AgentsStyle.gradeStrong
    static let rowName = PublicTextStyle(13, color: PublicColor.muted)
    static let value = PublicTextStyle(15, tabular: true, color: PublicColor.muted, maxScale: 1.3)
    static let best = PublicTextStyle(15, .bold, tabular: true, maxScale: 1.3)
    static let slotHead = PublicTextStyle(12, color: PublicColor.muted)
    static let slotAgent = PublicTextStyle(13, .semibold, color: PublicColor.figureDim)
    static let footnote = PublicTextStyle(13, color: PublicColor.detail)
}
