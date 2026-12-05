import Foundation

enum GradingCalibration {
    static let fourLineStartShare = 1.0 / 3

    static let ceilingFactor = 1 + (4 + fourLineStartShare) / 4

    static let tierFloors: [(BuildGrade.Tier, Double)] = [(.god, 1.0), (.sss, 0.9), (.ss, 0.8), (.s, 0.7), (.a, 0.6)]

    static func penalty(_ fit: AgentBuildProfile.MainStatFit) -> Double {
        switch fit {
        case .optimal: 0
        case .allowed: 0.03
        case .offRole: 0.10
        }
    }

    static func fourPiecePenalty(_ fit: BuildGrade.SetFit) -> Double {
        switch fit {
        case .preferred, .unguided: 0
        case .offProfile: 0.03
        case .missing: 0.06
        }
    }

    static func twoPiecePenalty(_ fit: BuildGrade.SetFit) -> Double {
        switch fit {
        case .preferred, .unguided: 0
        case .offProfile, .missing: 0.02
        }
    }
}
