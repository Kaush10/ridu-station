import StationDesignKit
import SwiftUI

/// A stationary control below the scrolling content. Only the selection moves.
struct DrawerTabs<Item: Hashable>: View {
    let items: [Item]
    let selection: Item
    let title: (Item) -> String
    let symbol: (Item) -> String
    let detail: (Item) -> String
    let identifier: String
    let select: (Item) -> Void
    @Namespace private var highlight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.self) { item in
                let selected = selection == item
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
                .accessibilityValue(detail(item))
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("\(identifier).tab.\(String(describing: item))")
            }
        }
        .padding(5)
        .glassEffect(.regular, in: .capsule)
        .animation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion), value: selection)
        .accessibilityIdentifier("\(identifier).tabs")
    }
}
