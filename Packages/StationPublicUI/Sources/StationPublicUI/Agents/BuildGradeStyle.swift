import StationCore
import StationDesignKit
import SwiftUI

struct GradeLetters: View {
    let text: String
    let size: CGFloat
    var lift: CGFloat = 0
    var selected = false

    var body: some View {
        let letters = Text(text)
            .fixedPublicFont(.text(size, .heavy, expanded: true))
            .tracking(-0.025 * size)
            .lineLimit(1)
        if let tier = BuildGrade.Tier(rawValue: text), !selected {
            letters.foregroundStyle(tier.ink)
                .overlay {
                    if lift > 0 && tier >= .god { GradeGleam { letters } }
                }
                .background {
                    if lift > 0 {
                        letters.foregroundStyle(tier.ink).brightness(-0.36).offset(y: lift).accessibilityHidden(true)
                    }
                }
        } else {
            letters.foregroundStyle(selected ? PublicColor.ground : PublicColor.inactiveMetal)
        }
    }
}

private struct GradeGleam<ShapeContent: View>: View {
    @ViewBuilder let shape: () -> ShapeContent
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var swept = false

    var body: some View {
        if !reduced {
            let edge: CGFloat = swept ? 1.15 : -0.6
            shape()
                .foregroundStyle(LinearGradient(colors: [.clear, PublicColor.white.opacity(0.8), .clear],
                                                startPoint: UnitPoint(x: edge, y: 0.45),
                                                endPoint: UnitPoint(x: edge + 0.45, y: 0.55)))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .onAppear { withAnimation(PublicMotion.glossSweep.delay(0.22)) { swept = true } }
        }
    }
}

struct GradeMeter: View {
    let report: BuildGrade.Report
    var compact = false

    var body: some View {
        VStack(spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                if compact {
                    GradeLetters(text: report.tier.rawValue, size: 20, lift: 1)
                    Spacer(minLength: 4)
                }
                Text(report.score, format: .percent.precision(.fractionLength(1)).rounded(rule: .down))
                    .fixedPublicFont(.text(15, .bold, tabular: true))
                    .foregroundStyle(report.tier.ink)
                if !compact {
                    Spacer(minLength: 4)
                    Text("BUILD SCORE").publicText(PublicTextStyle(9, .semibold, tracking: 0.08, color: PublicColor.muted))
                }
            }
            GeometryReader { box in
                let width = box.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(LinearGradient(colors: [PublicColor.black, PublicColor.bezel], startPoint: .top, endPoint: .bottom))
                        .overlay { Capsule().strokeBorder(PublicColor.white.opacity(0.08), lineWidth: 0.6) }
                    Capsule().fill(report.tier.ink)
                        .overlay {
                            Capsule().fill(LinearGradient(colors: [PublicColor.white.opacity(0.28), .clear, PublicColor.black.opacity(0.14)],
                                                          startPoint: .top, endPoint: .bottom))
                        }
                        .overlay {
                            if report.tier >= .god { GradeGleam { Capsule() } }
                        }
                        .frame(width: width * report.score)
                    ForEach([BuildGrade.Tier.sss, .god, .zero], id: \.self) { tier in
                        Capsule().fill(tier == .sss ? AnyShapeStyle(PublicColor.white) : AnyShapeStyle(tier.ink))
                            .frame(width: tier == .zero ? 3 : 2, height: 12)
                            .background { Capsule().fill(PublicColor.black.opacity(0.64)).padding(-1) }
                            .position(x: width * tier.minimumScore, y: 4)
                    }
                }
                .frame(height: 8)
            }
            .frame(height: 8)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, compact ? 8 : 10)
        .publicSurface(compact ? AgentSheetStyle.lcd(16) : AgentSheetStyle.slotDetail)
        .accessibilityElement(children: .combine)
    }
}
