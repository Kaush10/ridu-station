import StationCore
import StationDesignKit
import SwiftUI

struct SupportMark: View {
    let complete: Bool
    let size: CGFloat

    var body: some View {
        Image(systemName: complete ? "checkmark.circle.fill" : "circle.dashed")
            .fixedPublicFont(.symbol(size, .semibold))
            .foregroundStyle(complete ? PublicColor.liveGreen : PublicColor.figureDim)
            .accessibilityLabel(complete ? "Support complete" : "Support in progress")
    }
}

struct SupportHeader: View {
    let progress: SupportProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("SUPPORT BUILD")
                .publicText(PublicTextStyle(10, .semibold, tracking: 0.07, color: PublicColor.muted))
                .frame(height: 20)
            HStack(spacing: 12) {
                SupportMark(complete: progress.complete, size: 36)
                    .accessibilityHidden(true)
                Text(progress.label).publicText(AgentSheetStyle.tier(22))
                    .lineLimit(1).minimumScaleFactor(0.72)
                Spacer(minLength: 4)
                Text("\(progress.met) / \(progress.goalCount)").publicText(BuildStyle.labelStrong, color: PublicColor.figureDim)
            }
            .frame(height: 52)
            GradeMeter(support: progress)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("build.support.status")
    }
}

struct SupportSkillMenu: View {
    let agent: AgentID
    let progress: SupportProgress
    let mindscape: Int
    @Environment(PublicStation.self) private var station

    private func goal(_ kind: SkillKind) -> String {
        kind == .core ? "Core F" : "\(BuildFormat.skill(kind)) \(SupportProgress.moveCap(mindscape: mindscape))"
    }

    var body: some View {
        let order = [SkillKind.core] + SkillKind.allCases.filter { $0 != .core }
        Menu {
            Section("Skills to max") {
                ForEach(order, id: \.self) { kind in
                    let selected = progress.skills.contains(kind)
                    Toggle(goal(kind), isOn: Binding(get: { selected }, set: { enabled in
                        var skills = progress.skills
                        if enabled { skills.insert(kind) } else { skills.remove(kind) }
                        Task { await station.setSupportSkills(skills, agent: agent) }
                    }))
                    .disabled(selected && progress.skills.count == 1)
                }
            }
        } label: {
            HStack(spacing: 10) {
                SupportMark(complete: progress.skillsMet, size: 18)
                    .frame(width: 30)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Skill goals").publicText(PublicTextStyle(14, .semibold))
                    Text(order.filter(progress.skills.contains).map(goal).joined(separator: " · "))
                        .publicText(BuildStyle.small, color: PublicColor.figureDim)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.up.chevron.down").publicText(BuildStyle.small)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .accessibilityIdentifier("build.support.skills")
        .accessibilityHint("Choose which skills to max")
    }
}
