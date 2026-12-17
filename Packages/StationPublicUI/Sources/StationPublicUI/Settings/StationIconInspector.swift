#if RIDU_PAID_PASS && os(iOS)
import StationDesignKit
import SwiftUI

struct StationIconInspector: View {
    @Binding var preview: StationIcon
    @Binding var dark: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced

    private let icons = StationIcon.collection
    private var index: Int { icons.firstIndex(of: preview) ?? 0 }

    var body: some View {
        GeometryReader { screen in
            let compact = screen.size.height < 700
            VStack(spacing: 0) {
                stage
                appearance
                    .padding(.top, compact ? 12 : 19)
                Button("Back to icons") { dismiss() }
                    .buttonStyle(PublicKeyStyle(kind: .metal, height: 55,
                                                label: PublicTextStyle(17, .semibold, tracking: -0.012)))
                    .padding(.horizontal, 24)
                    .padding(.top, compact ? 16 : 33)
                    .accessibilityIdentifier("public.icons.inspector.back")
            }
            .padding(.bottom, compact ? 12 : max(12, 64 - screen.safeAreaInsets.bottom))
        }
        .background(PublicColor.ground.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sensoryFeedback(PublicHaptics.selection, trigger: preview.id)
        .sensoryFeedback(PublicHaptics.segment, trigger: dark)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { dismiss() }
    }

    private var stage: some View {
        GeometryReader { area in
            samples(in: area.size)
                .deckFace(preview.id)
                .contentShape(Rectangle())
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Icon preview")
                .accessibilityValue("\(preview.name), \(index + 1) of \(icons.count), \(dark ? "Dark" : "Light")")
                .accessibilityHint("Double-tap to compare appearances. iOS chooses the Home Screen appearance.")
                .accessibilityAction { dark.toggle() }
                .accessibilityIdentifier("public.icons.inspector.preview")
                .deckPager { step in
                    let next = index + step
                    if icons.indices.contains(next) { preview = icons[next] }
                }
        }
        .overlay(alignment: .top) {
            Capsule()
                .fill(PublicColor.muted.opacity(0.59))
                .frame(width: 44, height: 4)
                .padding(.top, 8)
                .frame(maxWidth: .infinity, minHeight: PublicMetric.tap, alignment: .top)
                .contentShape(Rectangle())
                .gesture(DragGesture().onEnded { drag in
                    if drag.translation.height > 44 && drag.translation.height > abs(drag.translation.width) {
                        dismiss()
                    }
                })
                .accessibilityHidden(true)
        }
        .background {
            PublicSurface(shape: .rounded(PublicRadius.heroSlab), paints: [
                .linear(angle: 152, stops: [
                    .init(color: Color(rgba: dark ? 0x292B2EFF : 0xF9FAFCFF), location: 0),
                    .init(color: Color(rgba: dark ? 0x17181BFF : 0xC8C9CDFF), location: 1),
                ]),
            ])
            .deckFace(dark)
        }
        .clipShape(.rect(cornerRadius: PublicRadius.heroSlab, style: .circular))
    }

    private func samples(in size: CGSize) -> some View {
        let side = max(60, min(296, size.width - 48, size.height - 226))
        // Keep the Home Screen icon at 60 pt. Compress the three gaps around the artwork first.
        let space = max(0, size.height - side - 160)
        let ink = dark ? PublicColor.white : Color(rgba: 0x111214FF)
        let tint = Color(rgba: dark ? preview.dark : preview.light)
        return VStack(spacing: 0) {
            Text(preview.name)
                .publicText(PublicTextStyle(21, .semibold, tracking: -0.012, color: ink))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .padding(.horizontal, 16)
                .frame(height: 46)
                .padding(.top, 26)
            StationIconArt(icon: preview, side: side, dark: dark)
                .publicCastShadow(tint.opacity(0.32), radius: 13.5, y: 10, shape: .continuous(side * 0.225))
                .onTapGesture { dark.toggle() }
                .padding(.top, min(22, space * 0.16))
            StationIconArt(icon: preview, side: 60, dark: dark)
                .padding(.top, space * 62 / 143)
            Text("Ridu Station")
                .publicText(PublicTextStyle(13, .medium, tracking: -0.012, color: ink, maxScale: 1.3))
                .frame(height: 21)
                .padding(.top, 7)
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .deckFace(dark)
    }

    private var appearance: some View {
        HStack(spacing: 2) {
            appearanceButton("Light", isDark: false)
            appearanceButton("Dark", isDark: true)
        }
        .background(alignment: dark ? .trailing : .leading) {
            PublicSurface(shape: .rounded(PublicRadius.well),
                          paints: [.vertical([(0x58595DFF, 0), (0x333438FF, 1)])],
                          shadows: [.inset(0, 1, 1, 0, 0xFFFFFF50)])
                .frame(width: 113, height: 38)
        }
        .animation(reduced ? nil : PublicMotion.tabSnap, value: dark)
        .padding(.horizontal, 3)
        .publicSurface(PublicSurface(shape: .rounded(PublicRadius.well + 3),
                                     paints: [.solid(Color(rgba: 0x050506FF))],
                                     shadows: [.inset(0, 1, 6, 0, 0x000000FF), .outer(0, 1, 0, 0, 0xFFFFFF30)]))
    }

    private func appearanceButton(_ title: String, isDark: Bool) -> some View {
        Button { dark = isDark } label: {
            Text(title)
                .publicText(PublicTextStyle(16, .semibold, tracking: -0.012))
                .frame(width: 113, height: PublicMetric.tap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) preview")
        .accessibilityAddTraits(dark == isDark ? .isSelected : [])
        .accessibilityIdentifier("public.icons.inspector.\(isDark ? "dark" : "light")")
    }
}
#endif
