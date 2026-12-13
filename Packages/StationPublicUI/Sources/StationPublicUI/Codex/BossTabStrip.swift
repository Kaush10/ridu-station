import StationDesignKit
import SwiftUI

struct BossTabStrip: View {
    let tab: BossDossierTab
    let detail: (BossDossierTab) -> String
    let select: (BossDossierTab) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(BossDossierTab.allCases) { item in
                let selected = item == tab
                Button { select(item) } label: {
                    VStack(spacing: 4) {
                        Image(systemName: item.symbol)
                            .fixedPublicFont(.symbol(17, .semibold))
                            .foregroundStyle(selected ? PublicColor.chromeSatinInk : PublicColor.figureDim)
                            .frame(width: 56, height: 26)
                            .background {
                                Self.key
                                    .scaleEffect(x: selected || reduceMotion ? 1 : 0.65, y: 1)
                                    .opacity(selected ? 1 : 0)
                            }
                        Text(item.title)
                            .publicText(PublicTextStyle(13, .semibold, maxScale: 1.3),
                                        color: selected ? PublicColor.onAirPhosphor : PublicColor.figureDim)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .contentShape(.rect)
                    .animation(PublicMotion.reducedToFade(PublicMotion.tabSnap, reduceMotion),
                               value: selected)
                }
                .buttonStyle(AgentsPressStyle())
                .accessibilityLabel(item.title)
                .accessibilityValue(detail(item))
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("bossDossier.tab.\(item.rawValue)")
            }
        }
        .background {
            PublicSurface.instrumentWell(radius: PublicRadius.well)
                .crtGlass(radius: PublicRadius.well, depth: .strip)
        }
        .drawerFrame()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bossDossier.tabs")
    }

    private static let key = PublicSurface.chrome(.satin, shape: .rounded(PublicRadius.iconWell),
                                                  keyline: false, glint: false)
}

private extension BossDossierTab {
    var symbol: String {
        switch self {
        case .thisCycle: "calendar"
        case .bossIntel: "scope"
        case .yourRuns: "list.bullet.rectangle"
        }
    }
}
