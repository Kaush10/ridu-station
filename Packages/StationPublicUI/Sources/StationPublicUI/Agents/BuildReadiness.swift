import StationCore
import StationDesignKit
import SwiftUI

enum BuildReadiness: Equatable {
    case missing, unknown, mismatch, training, built, maxed

    static func weapon(_ engine: BuildBoard.Engine?, matches: Bool?) -> Self {
        guard let engine else { return .missing }
        guard engine.isSignature || matches != nil else { return .unknown }
        guard engine.isSignature || matches == true else { return .mismatch }
        guard engine.level >= 60 else { return .training }
        return engine.isSignature ? .maxed : .built
    }

    static func skills(_ levels: [SkillKind: Int], mindscape: Int) -> Self {
        let bonus = SupportProgress.moveCap(mindscape: mindscape) - 12
        let moves = SkillKind.allCases.filter { $0 != .core }.compactMap { levels[$0] }
        guard let core = levels[.core], moves.count == SkillKind.allCases.count - 1 else { return .unknown }
        guard core >= 7 else { return .training }
        if moves.allSatisfy({ $0 >= 12 + bonus }) { return .maxed }
        return moves.filter { $0 >= 10 + bonus }.count >= 2 ? .built : .training
    }

    var label: String {
        switch self {
        case .missing: "Unequipped"
        case .unknown: "No data"
        case .mismatch: "Off specialty"
        case .training: "In progress"
        case .built: "Built"
        case .maxed: "Maxed"
        }
    }

    var tint: Color {
        switch self {
        case .maxed: PublicColor.amber
        case .built: PublicColor.liveGreen
        case .mismatch: PublicColor.down
        default: PublicColor.figureDim
        }
    }
}

struct BuildReadinessRow: View {
    let board: BuildBoard
    let engine: () -> Void
    let skills: () -> Void
    @Environment(PublicStation.self) private var station

    var body: some View {
        let match = board.engine.flatMap { weapon in
            station.inputs.catalog.wEngines.first { $0.id == weapon.id }.flatMap { known in
                board.agent.specialty.map { $0 == known.specialty }
            }
        }
        HStack(spacing: 8) {
            tile("W-Engine", status: .weapon(board.engine, matches: match), action: engine)
                .disabled(board.engine == nil)
            let status = board.agent.support.map { $0.skillsMet ? BuildReadiness.built : .training }
                ?? .skills(board.build?.skills ?? [:], mindscape: board.agent.mindscape)
            tile("Skills", status: status, action: skills)
        }
    }

    private func tile(_ title: String, status: BuildReadiness, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title.uppercased()).publicText(PublicTextStyle(10, .semibold, tracking: 0.07, color: PublicColor.muted))
                    Text(status.label).publicText(PublicTextStyle(15, .bold), color: status.tint)
                }
                Spacer(minLength: 0)
                Image(systemName: status == .maxed || status == .built ? "checkmark.circle.fill" : "circle.dashed")
                    .fixedPublicFont(.symbol(18, .semibold))
                    .foregroundStyle(status.tint)
            }
            .lineLimit(1).minimumScaleFactor(0.78)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 50, maxHeight: .infinity)
            .background(status.tint.opacity(0.05), in: .rect(cornerRadius: PublicRadius.instrument, style: .circular))
            .publicSurface(AgentSheetStyle.lcd(PublicRadius.instrument))
        }
        .buttonStyle(AgentsPressStyle())
    }
}
