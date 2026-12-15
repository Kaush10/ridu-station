#if os(iOS)
import StationDesignKit
import SwiftUI

/// Every icon lands on the wall after a verified purchase. Picking one only previews it.
struct StationIconUnlocked: View {
    let icons: [StationIcon]
    let title: String
    let current: StationIcon
    let dark: Bool
    @Binding var preview: StationIcon
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var landed = false
    @State private var side: CGFloat = 0
    private static let columns = 6
    private static let gap: CGFloat = 10

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            // Art decodes per size, so the wall waits for its measured tile rather than guessing one.
            if side > 0 { wall.padding(.top, 24) }
            StationIconHeading(title: title, detail: """
                \(current.name) is still on your Home Screen.
                Nothing changes until you choose.
                """)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            let gaps = Self.gap * CGFloat(Self.columns - 1)
            side = min(72, max(PublicMetric.tap, ((width - gaps) / CGFloat(Self.columns)).rounded(.down)))
        }
    }

    private var wall: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(side), spacing: Self.gap), count: Self.columns),
                  spacing: 16) {
            ForEach(Array(icons.enumerated()), id: \.element.id) { index, icon in
                StationIconTile(icon: icon, side: side, dark: dark, picked: preview == icon,
                                current: current == icon, lamp: 5, lampDrop: 11) { preview = icon }
                    .scaleEffect(landed || reduced ? 1 : 0.6)
                    .offset(y: landed || reduced ? 0 : -18)
                    .opacity(landed ? 1 : 0)
                    .animation(reduced ? PublicMotion.headFade : PublicMotion.passLatch.delay(Double(index) * 0.025),
                               value: landed)
            }
        }
        .frame(maxWidth: .infinity)
        .onAppear { landed = true }
    }
}

struct StationIconTile: View {
    let icon: StationIcon
    let side: CGFloat
    let dark: Bool
    /// The ring marks the icon on screen. The lamp marks the one on the Home Screen.
    let picked: Bool
    let current: Bool
    var lamp: CGFloat = 6
    var lampDrop: CGFloat = 13
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            StationIconArt(icon: icon, side: side, dark: dark)
                .overlay {
                    RoundedRectangle(cornerRadius: side * 0.225 + 4, style: .continuous)
                        .stroke(PublicColor.text, lineWidth: 2)
                        .padding(-4)
                        .opacity(picked ? 1 : 0)
                        .animation(PublicMotion.light, value: picked)
                }
                .overlay(alignment: .bottom) {
                    if current {
                        AccountLamp(lamp: .green, size: lamp)
                            .offset(y: lampDrop)
                    }
                }
                .publicChromeSink()
        }
        .buttonStyle(PublicChromePressStyle(haptic: PublicHaptics.selection))
        .accessibilityLabel(icon.name)
        .accessibilityValue(current ? "On Home Screen" : "")
        .accessibilityAddTraits(picked ? .isSelected : [])
        .accessibilityIdentifier("public.icons.\(icon.id)")
    }
}
#endif
