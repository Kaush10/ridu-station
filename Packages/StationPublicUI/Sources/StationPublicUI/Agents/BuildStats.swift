import StationCore
import StationDesignKit
import SwiftUI

struct BuildStats: View {
    let board: BuildBoard
    @Binding var filled: Bool
    var isReading = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if board.build == nil {
            Text(isReading ? "Reading \(board.agent.name)’s build…"
                           : "Stats and skills show once \(board.agent.name)’s build is read.")
                .publicText(BuildStyle.body)
        } else {
            if board.report != nil, !board.gradedStats.isEmpty {
                graded
            }
            let other = board.report == nil ? board.statColumns.left + board.statColumns.right : board.otherStats
            if !other.isEmpty {
                section("Other stats") {
                    let columns = otherColumns(other)
                    HStack(alignment: .top, spacing: 14) {
                        column(columns.left)
                        column(columns.right)
                    }
                }
            }
            if let skills = board.build?.skills, !skills.isEmpty {
                section("Skill levels") {
                    HStack(spacing: 6) {
                        ForEach([SkillKind.basic, .dodge, .assist, .special, .chain, .core], id: \.self) { kind in
                            skill(kind, level: skills[kind])
                        }
                    }
                }
            }
        }
    }

    private var graded: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(["Graded stats", board.roleClass?.displayName].compactMap { $0 }.joined(separator: " · ").uppercased())
                    .publicText(AgentSheetStyle.sectionLabel)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 6)
                Text("OUTSIDE COMBAT").publicText(AgentSheetStyle.sectionLabel, color: PublicColor.white.opacity(0.35))
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .topLeading), count: 2),
                      alignment: .leading, spacing: 12) {
                ForEach(board.gradedStats, id: \.stat) { stat in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(BuildFormat.mainName(stat.stat)).publicText(BuildStyle.statName)
                        Text(BuildFormat.amount(stat)).publicText(AgentSheetStyle.tier(26))
                        if let target = board.breakpoints.first(where: { $0.stat == stat.stat }) {
                            BuildBreakpointMeter(target: target, filled: filled || reduceMotion,
                                                 fill: stat.stat == .critRate ? PublicColor.a1Green : nil)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .task(id: board.gradedStats) {
            guard !filled else { return }
            if reduceMotion {
                filled = true
            } else {
                await Task.yield()
                guard !Task.isCancelled else { return }
                withAnimation(PublicMotion.fill) { filled = true }
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            AgentSheetStyle.hairline.frame(height: 1).padding(.bottom, 4)
            Text(title.uppercased())
                .publicText(AgentSheetStyle.sectionLabel, color: PublicColor.white.opacity(0.35))
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func otherColumns(_ stats: [StatAmount]) -> (left: [StatAmount], right: [StatAmount]) {
        let leftOrder: [StatKind] = [.atk, .def, .impact]
        let rightOrder: [StatKind] = [.pen, .anomalyMastery, .anomalyProficiency]
        let left = leftOrder.compactMap { kind in stats.first { $0.stat == kind } }
        let right = rightOrder.compactMap { kind in stats.first { $0.stat == kind } }
        let remaining = stats.filter { !leftOrder.contains($0.stat) && !rightOrder.contains($0.stat) }
        let split = min(remaining.count, max(0, (stats.count + 1) / 2 - left.count))
        return (left + remaining.prefix(split), right + remaining.dropFirst(split))
    }

    private func column(_ stats: [StatAmount]) -> some View {
        VStack(spacing: 6) {
            ForEach(stats, id: \.stat) { stat in
                HStack {
                    Text(BuildFormat.mainName(stat.stat)).publicText(PublicTextStyle(13, color: PublicColor.white.opacity(0.6)))
                    Spacer(minLength: 4)
                    Text(BuildFormat.amount(stat)).publicText(PublicTextStyle(13, .semibold, tabular: true))
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func skill(_ kind: SkillKind, level: Int?) -> some View {
        let core = kind == .core
        return VStack(alignment: .leading, spacing: 4) {
            Text(BuildFormat.skill(kind).uppercased())
                .publicText(PublicTextStyle(10, tracking: 0.08, color: PublicColor.white.opacity(0.45)))
            Text(level.map { core ? BuildFormat.core($0) : "\($0)" } ?? "–")
                .publicText(AgentSheetStyle.tier(18))
            GeometryReader { geometry in
                Capsule().fill(PublicColor.white.opacity(0.12))
                    .overlay(alignment: .leading) {
                        Capsule().fill(PublicColor.a1Green)
                            .frame(width: geometry.size.width * min(1, max(0, Double((level ?? 0) - (core ? 1 : 0)) / (core ? 6 : 12))))
                    }
            }
            .frame(height: 3)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}


struct BuildBreakpointMeter: View {
    let target: BuildBoard.Breakpoint
    let filled: Bool
    var height: CGFloat = 4
    var fill: Color?

    var body: some View {
        let met = target.remaining == 0
        let goal = BuildFormat.whole(StatAmount(target.stat, target.target))
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geometry in
                Capsule().fill(PublicColor.lampOff)
                    .overlay(alignment: .leading) {
                        Capsule().fill(fill ?? (met ? PublicColor.up : PublicColor.amber))
                            .frame(width: geometry.size.width * (filled ? target.fraction : 0))
                    }
            }
            .frame(height: height)
            Text(met ? "Met" : "\(BuildFormat.value(target.remaining, stat: target.stat)) short of \(goal)")
                .publicText(BuildStyle.small, color: met ? PublicColor.up : PublicColor.amber)
        }
    }
}
