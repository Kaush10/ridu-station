import StationDesignKit
import SwiftUI

struct DrawerTabs<Item: Hashable>: View {
    let items: [Item]
    let selection: Item
    let title: (Item) -> String
    var symbol: ((Item) -> String)?
    let detail: (Item) -> String
    let identifier: String
    let select: (Item) -> Void
    @Namespace private var highlight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if symbol != nil {
                tabs
                    .padding(5)
                    .glassEffect(.regular, in: .capsule)
            } else {
                tabs.padding(.horizontal, 12)
            }
        }
        .animation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion), value: selection)
        .accessibilityIdentifier("\(identifier).tabs")
    }

    private var tabs: some View {
        HStack(spacing: symbol == nil ? 6 : 0) {
            ForEach(items, id: \.self) { item in
                button(item, selected: selection == item)
                    .accessibilityValue(detail(item))
                    .accessibilityAddTraits(selection == item ? .isSelected : [])
                    .accessibilityIdentifier("\(identifier).tab.\(String(describing: item))")
            }
        }
    }

    @ViewBuilder private func button(_ item: Item, selected: Bool) -> some View {
        if let symbol {
            Button { select(item) } label: {
                VStack(spacing: 3) {
                    Image(systemName: symbol(item))
                        .fixedPublicFont(.symbol(17, .semibold))
                        .frame(height: 20)
                        .accessibilityHidden(true)
                    Text(title(item))
                        .publicText(PublicTextStyle(12, .semibold, maxScale: 1.25),
                                    color: selected ? PublicColor.amber : PublicColor.figureDim)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .foregroundStyle(selected ? PublicColor.amber : PublicColor.figureDim)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background {
                    if selected {
                        Capsule().fill(PublicColor.white.opacity(0.12))
                            .matchedGeometryEffect(id: "selection", in: highlight)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(AgentsPressStyle())
        } else {
            Button { select(item) } label: {
                Text(title(item))
                    .publicText(PublicTextStyle(14, .semibold, maxScale: 1.25),
                                color: selected ? PublicColor.chromeSatinInk : PublicColor.a1Green)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.horizontal, 4)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background {
                        if selected {
                            key(DeckSlab.satinTab)
                                .matchedGeometryEffect(id: "selection", in: highlight)
                        }
                    }
                    .publicSurface(key(DeckSlab.darkTab))
                    .contentShape(.rect)
            }
            .buttonStyle(DeckTabPressStyle(selected: selected))
            .zIndex(selected ? 1 : 0)
        }
    }

    private func key(_ material: PublicSurface) -> PublicSurface {
        var key = material
        key.shape = .rounded(DeckSlab.tabFoot)
        return key
    }
}
