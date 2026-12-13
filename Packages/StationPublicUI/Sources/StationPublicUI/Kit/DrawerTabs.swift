import StationDesignKit
import SwiftUI

struct DrawerTabs<Item: Hashable>: View {
    let items: [Item]
    let selection: Item
    let title: (Item) -> String
    let detail: (Item) -> String
    let identifier: String
    var showsReadout = false
    let select: (Item) -> Void
    @Namespace private var highlight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.self) { item in
                let selected = selection == item
                Button { select(item) } label: {
                    VStack(spacing: 2) {
                        Text(title(item))
                            .publicText(PublicTextStyle(14, .semibold, maxScale: 1.25),
                                        color: selected ? PublicColor.chromePolishedInk : PublicColor.figureDim)
                        if showsReadout {
                            let value = detail(item)
                            Text(value).publicRoll(value)
                                .fixedPublicFont(.lcd(11, .medium))
                                .foregroundStyle(selected ? PublicColor.chromeSatinInk : PublicColor.onAirPhosphor)
                                .accessibilityHidden(true)
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, minHeight: showsReadout ? 56 : 44)
                    .background {
                        if selected {
                            AgentSheetStyle.satin(11)
                                .matchedGeometryEffect(id: "selection", in: highlight)
                                .padding(.vertical, 5)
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
        .padding(.horizontal, 5)
        .glassEffect(.station, in: .rect(cornerRadius: 16))
        .animation(PublicMotion.reducedToFade(PublicMotion.channelSwitch, reduceMotion), value: selection)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("\(identifier).tabs")
    }
}
