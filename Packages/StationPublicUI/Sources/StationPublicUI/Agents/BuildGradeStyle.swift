import StationCore
import StationDesignKit
import SwiftUI

struct GradeLetters: View {
    let text: String
    let size: CGFloat
    var lift: CGFloat = 0
    var selected = false
    var earned = true

    var body: some View {
        let font = StationFontSpec.text(size, .heavy, expanded: true)
        let letters = Text(text)
            .fixedPublicFont(font)
            .tracking(-0.025 * size)
            .lineLimit(1)
        if let tier = BuildGrade.Tier(rawValue: text), !selected {
            let rare = earned && tier >= .god
            Group {
                if lift > 0 {
                    letters.publicChromeText(tier.metal, font: font, lift: lift)
                } else {
                    letters.foregroundStyle(tier.ink)
                }
            }
            .background {
                if rare && lift > 0 {
                    EllipticalGradient(colors: [tier.lightColor.opacity(0.16), .clear],
                                       center: .center, startRadiusFraction: 0.12, endRadiusFraction: 0.5)
                        .padding(.horizontal, -size * 0.36)
                        .padding(.vertical, -size * 0.18)
                        .allowsHitTesting(false)
                }
            }
            .overlay {
                if rare {
                    GradeLight(tier: tier, surface: .letters(raised: lift > 0)) { letters }
                }
            }
        } else {
            letters.foregroundStyle(selected ? PublicColor.ground : PublicColor.inactiveMetal)
        }
    }
}

struct GradeMeter: View {
    private let tier: BuildGrade.Tier?
    private let score: Double
    private let compact: Bool

    init(report: BuildGrade.Report, compact: Bool = false) {
        tier = report.tier
        score = report.score
        self.compact = compact
    }

    init(support: SupportProgress, compact: Bool = false) {
        tier = nil
        score = support.fraction
        self.compact = compact
    }

    var body: some View {
        VStack(spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                if tier == nil {
                    if compact {
                        SupportMark(complete: score == 1, size: 19)
                        Text("Support").publicText(BuildStyle.labelStrong)
                        Spacer(minLength: 4)
                    }
                    Text(score, format: .percent.precision(.fractionLength(0)))
                        .fixedPublicFont(.text(15, .bold, tabular: true))
                        .foregroundStyle(PublicColor.figureDim)
                } else if let tier {
                    if compact {
                        GradeLetters(text: tier.rawValue, size: 20, lift: 1)
                        Spacer(minLength: 4)
                    }
                    Text(score, format: .percent.precision(.fractionLength(1)).rounded(rule: .down))
                        .fixedPublicFont(.text(15, .bold, tabular: true))
                        .foregroundStyle(tier.ink)
                }
                if !compact {
                    Spacer(minLength: 4)
                    Text(tier != nil ? "BUILD SCORE" : "GOALS MET")
                        .publicText(PublicTextStyle(9, .semibold, tracking: 0.08, color: PublicColor.muted))
                }
            }
            GeometryReader { box in
                let width = box.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(LinearGradient(colors: [PublicColor.crtInk, PublicColor.ground],
                                                  startPoint: .top, endPoint: .bottom))
                        .overlay { Capsule().strokeBorder(PublicColor.white.opacity(0.045), lineWidth: 0.5) }
                    Capsule().fill(tier?.meterFill ?? AnyShapeStyle(PublicColor.inactiveMetal))
                        .overlay {
                            if let tier, tier >= .god { GradeLight(tier: tier, surface: .bar) { Capsule() } }
                        }
                        .frame(width: width * score)
                    ForEach(tier == nil ? [] : [BuildGrade.Tier.sss, .god, .zero], id: \.self) { tier in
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
        .publicSurface(.well(radius: PublicRadius.instrument))
        .accessibilityElement(children: .combine)
    }
}
