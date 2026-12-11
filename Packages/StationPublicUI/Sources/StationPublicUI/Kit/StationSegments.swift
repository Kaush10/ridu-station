import StationDesignKit
import SwiftUI

/// A segmented switch drawn to the Paper spec: a translucent track, and a raised thumb under the chosen label. It stands
/// in for the stock segmented Picker, whose system rendering does not match the boards.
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
    var deselect: (() -> Void)?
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
                    guard !isSelected else { deselect?(); return }
                    withAnimation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion)) { selection = option.value }
                } label: {
                    Text(option.title)
                        .publicText(label(selected: isSelected))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 2)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background {
                            if isSelected {
                                PublicSurface(shape: .rounded(7), paints: [.solid(Self.thumbFill)],
                                              shadows: shadows)
                                    .matchedGeometryEffect(id: "thumb", in: thumb)
                            }
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityValue("\(index + 1) of \(options.count)")
            }
        }
        .padding(2)
        .frame(minHeight: style == .standard ? 32 : 30)
        .fixedSize(horizontal: false, vertical: true)
        .background { PublicSurface(shape: .rounded(9), paints: [.solid(Self.track)], shadows: []) }
        .sensoryFeedback(.selection, trigger: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}
