#if RIDU_PAID_PASS && os(iOS)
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
    private var columns: Int { icons.count <= 4 ? 2 : icons.count <= 6 ? 3 : 6 }
    private var gap: CGFloat { columns == 2 ? 22 : columns == 3 ? 16 : 10 }

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            // Art decodes per size, so the wall waits for its measured tile rather than guessing one.
            if side > 0 { wall.padding(.top, icons.count <= 6 ? 48 : 24).padding(.bottom, icons.count <= 6 ? 16 : 0) }
            StationIconHeading(title: title, detail: "\(current.name) stays on your Home Screen until you choose another.")
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            let gaps = gap * CGFloat(columns - 1)
            side = min(columns == 2 ? 142 : columns == 3 ? 112 : 72, max(1, ((width - gaps) / CGFloat(columns)).rounded(.down)))
        }
    }

    private var wall: some View {
        VStack(spacing: max(gap, 16)) {
            ForEach(Array(stride(from: 0, to: icons.count, by: columns)), id: \.self) { start in
                HStack(spacing: gap) {
                    ForEach(start..<min(start + columns, icons.count), id: \.self) { index in
                        tile(icons[index], at: index)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .onAppear { landed = true }
    }

    private func tile(_ icon: StationIcon, at index: Int) -> some View {
        StationIconTile(icon: icon, side: side, dark: dark, picked: preview == icon,
                        current: current == icon, lamp: 5, lampDrop: 11) { preview = icon }
            .scaleEffect(landed || reduced ? 1 : 0.6)
            .offset(y: landed || reduced ? 0 : -18)
            .opacity(landed ? 1 : 0)
            .animation(reduced ? PublicMotion.headFade : PublicMotion.passLatch.delay(Double(index) * 0.025),
                       value: landed)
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
