import StationDesignKit
import SwiftUI

/// Raised selection on a translucent track. Labels can wrap at larger text sizes.
struct StationSegments<Value: Hashable>: View {
    struct Option: Identifiable {
        let value: Value
        let title: String
        var id: Value { value }
    }

    let title: String
    let options: [Option]
    @Binding var selection: Value
    enum Style { case standard, channel, goal }
    var style: Style = .standard
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var thumb

    private static var track: Color { Color(rgba: 0x7676803D) }
    private static var thumbFill: Color { Color(rgba: 0x636366FF) }
    private func label(selected: Bool) -> PublicTextStyle {
        let weight: Font.Weight = selected ? (style == .goal ? .bold : .semibold) : .medium
        return PublicTextStyle(style == .goal ? 12 : 13, weight,
                               color: selected ? PublicColor.white : Color(rgba: 0xEBEBF5CC), maxScale: 1.3)
    }

    private var shadows: [PublicShadow] {
        var result: [PublicShadow] = [.outer(0, 3, 8, 0, 0x0000001F)]
        if style != .goal { result.append(.outer(0, 3, 1, 0, 0x0000000A)) }
        if style == .standard { result.append(.outer(0, 0, 0, 0.5, 0x0000000A)) }
        return result
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                let isSelected = option.value == selection
                Button {
                    guard !isSelected else { return }
                    let motion = style == .channel ? PublicMotion.channelSwitch : PublicMotion.tabSnap
                    withAnimation(PublicMotion.reducedToFade(motion, reduceMotion)) { selection = option.value }
                } label: {
                    Text(option.title)
                        .publicText(label(selected: isSelected))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 2)
                        .frame(maxWidth: .infinity, minHeight: PublicMetric.tap - 4, maxHeight: .infinity)
                        .background {
                            if isSelected {
                                PublicSurface(shape: .rounded(7), paints: [.solid(Self.thumbFill)],
                                              shadows: shadows)
                                    .matchedGeometryEffect(id: "thumb", in: thumb)
                            }
                        }
                        .publicHitOutset(vertical: 2)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityValue("\(index + 1) of \(options.count)")
            }
        }
        .padding(2)
        .fixedSize(horizontal: false, vertical: true)
        .background { PublicSurface(shape: .rounded(9), paints: [.solid(Self.track)], shadows: []) }
        .sensoryFeedback(PublicHaptics.segment, trigger: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}
