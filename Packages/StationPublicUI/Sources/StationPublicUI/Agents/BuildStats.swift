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
                    let midpoint = (other.count + 1) / 2
                    HStack(alignment: .top, spacing: 14) {
                        column(other.prefix(midpoint))
                        column(other.dropFirst(midpoint))
                    }
                }
            }
            if let skills = board.build?.skills, !skills.isEmpty {
                section("Skill levels") {
                    HStack(spacing: 5) {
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
                Text(["Graded stats", board.roleClass?.displayName].compactMap { $0 }.joined(separator: " · "))
                    .publicText(BuildStyle.title)
                Spacer(minLength: 6)
                Text("Outside combat").publicText(BuildStyle.small)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .topLeading), count: 2),
                      alignment: .leading, spacing: 12) {
                ForEach(board.gradedStats, id: \.stat) { stat in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(BuildFormat.mainName(stat.stat)).publicText(BuildStyle.statName)
                        Text(BuildFormat.amount(stat)).publicText(AgentSheetStyle.tier(26))
                        if let target = board.breakpoints.first(where: { $0.stat == stat.stat }) {
                            BuildBreakpointMeter(target: target, filled: filled || reduceMotion)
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
            Text(title).publicText(BuildStyle.title).accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func column(_ stats: ArraySlice<StatAmount>) -> some View {
        VStack(spacing: 6) {
            ForEach(stats, id: \.stat) { stat in
                HStack {
                    Text(BuildFormat.mainName(stat.stat)).publicText(BuildStyle.small)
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
        return VStack(spacing: 4) {
            Text(BuildFormat.skill(kind).uppercased())
                .publicText(PublicTextStyle(8, .semibold, color: PublicColor.muted))
            Text(level.map { core ? BuildFormat.core($0) : "\($0)" } ?? "–")
                .publicText(AgentSheetStyle.tier(16))
            GeometryReader { geometry in
                Capsule().fill(PublicColor.lampOff)
                    .overlay(alignment: .leading) {
                        Capsule().fill(PublicColor.lampGreen)
                            .frame(width: geometry.size.width * min(1, max(0, Double((level ?? 0) - (core ? 1 : 0)) / (core ? 6 : 12))))
                    }
            }
            .frame(height: 3)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 3)
        .padding(.vertical, 7)
        .publicSurface(AgentSheetStyle.well(8))
        .accessibilityElement(children: .combine)
    }
}


struct BuildBreakpointMeter: View {
    let target: BuildBoard.Breakpoint
    let filled: Bool
    var height: CGFloat = 4

    var body: some View {
        let met = target.remaining == 0
        let goal = BuildFormat.whole(StatAmount(target.stat, target.target))
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geometry in
                Capsule().fill(PublicColor.lampOff)
                    .overlay(alignment: .leading) {
                        Capsule().fill(met ? PublicColor.up : PublicColor.amber)
                            .frame(width: geometry.size.width * (filled ? target.fraction : 0))
                    }
            }
            .frame(height: height)
            Text(met ? "Met" : "\(BuildFormat.value(target.remaining, stat: target.stat)) short of \(goal)")
                .publicText(BuildStyle.small, color: met ? PublicColor.up : PublicColor.amber)
        }
    }
}
