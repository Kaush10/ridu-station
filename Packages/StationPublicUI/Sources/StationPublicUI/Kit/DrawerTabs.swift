import StationDesignKit
import SwiftUI

struct DrawerTabs<Item: Hashable>: View {
    let items: [Item]
    let selection: Item
    let title: (Item) -> String
    let symbol: (Item) -> String
    let detail: (Item) -> String
    let identifier: String
    let select: (Item) -> Void
    @Environment(\.stationDrawerLandedLarge) private var full
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if full {
            HStack(spacing: 2) {
                ForEach(items, id: \.self) { item in
                    key(item)
                }
            }
            .padding(4)
            .background {
                PublicSurface.instrumentWell(radius: PublicRadius.well)
                    .overlay { CRTGlass(radius: PublicRadius.well, depth: .strip).opacity(0.42) }
            }
            .drawerFrame()
            .environment(\.stationSheetSurface, .solid)
            .padding(.horizontal, PublicMetric.gutter + 4)
            .padding(.top, 14)
            .padding(.bottom, 2)
            .background {
                LinearGradient(stops: [.init(color: .clear, location: 0),
                                       .init(color: PublicColor.recess.opacity(0.92), location: 0.24),
                                       .init(color: PublicColor.recess, location: 0.44)],
                               startPoint: .top, endPoint: .bottom)
                    .padding(.top, -24)
                    .ignoresSafeArea(edges: .bottom)
                    .allowsHitTesting(false)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("\(identifier).tabs")
            .transition(.opacity.animation(PublicMotion.wellReduced))
        }
    }

    private func key(_ item: Item) -> some View {
        let selected = item == selection
        let ink = selected ? PublicColor.chromeSatinInk : PublicColor.figureDim
        return Button { select(item) } label: {
            VStack(spacing: 4) {
                Image(systemName: symbol(item))
                    .fixedPublicFont(.symbol(17, .semibold))
                    .foregroundStyle(ink)
                    .frame(height: 20)
                Text(title(item))
                    .publicText(PublicTextStyle(13, .semibold, maxScale: 1.3), color: ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 5)
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 50)
            .background {
                AgentSheetStyle.satin(PublicRadius.iconWell)
                    .scaleEffect(selected || reduceMotion ? 1 : 0.94)
                    .opacity(selected ? 1 : 0)
            }
            .contentShape(.rect)
            .animation(PublicMotion.reducedToFade(PublicMotion.tabSnap, reduceMotion), value: selected)
        }
        .buttonStyle(AgentsPressStyle())
        .accessibilityLabel(title(item))
        .accessibilityValue(detail(item))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("\(identifier).tab.\(String(describing: item))")
    }
}
