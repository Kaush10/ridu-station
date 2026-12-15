#if os(iOS)
import StationDesignKit
import SwiftUI
import UIKit

struct StationIcon: Identifiable, Decodable, Equatable {
    let id: String
    let name: String
    let light: UInt32
    let dark: UInt32
    var alternateName: String? { id == "Station01" ? nil : id }
    var artwork: String { id + "Preview" }

    // Source-only builds have no icon pack. A partial pack must never offer a purchase.
    static let collection: [Self] = {
        guard let data = NSDataAsset(name: "StationIcons")?.data,
              let list = try? JSONDecoder().decode([Self].self, from: data),
              list.count > 1, list.first?.id == "Station01", Set(list.map(\.id)).count == list.count,
              let info = Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any],
              let primary = info["CFBundlePrimaryIcon"] as? [String: Any],
              primary["CFBundleIconName"] as? String == list.first?.id,
              let options = info["CFBundleAlternateIcons"] as? [String: Any],
              Set(options.keys) == Set(list.dropFirst().map(\.id)) else { return [] }
        return list
    }()
}

struct StationIconRow: View {
    @State private var active = UIApplication.shared.alternateIconName
    @State private var selection: StationIcon?
    private let icons = StationIcon.collection

    var body: some View {
        if let first = icons.first, UIApplication.shared.supportsAlternateIcons {
            let current = icons.first { $0.alternateName == active } ?? first
            SettingsSection("App icon")
            VStack(spacing: 0) {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 15) {
                        ForEach(icons) { icon in
                            Button { selection = icon } label: {
                                StationIconArt(icon: icon, side: 118, dark: false)
                                    .publicChromeSink()
                            }
                            .accessibilityLabel("Preview \(icon.name)")
                            .accessibilityIdentifier("public.settings.icon.\(icon.id)")
                            .buttonStyle(PublicChromePressStyle(haptic: PublicHaptics.selection))
                        }
                    }
                    .scrollTargetLayout()
                    .padding(16)
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned)
                Button { selection = current } label: {
                    HStack(spacing: 8) {
                        AccountLamp(lamp: .green)
                        Text(current.name).publicText(PublicTextStyle(15, .medium))
                        Spacer()
                        Text("\(icons.count) icons").publicText(PublicType.detail)
                        Image(systemName: "chevron.right").fixedPublicFont(.symbol(13, .semibold))
                            .foregroundStyle(PublicColor.detail)
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: PublicMetric.tap)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("public.settings.appIcons")
            }
            .padding(.bottom, 5)
            .clipShape(RoundedRectangle(cornerRadius: PublicRadius.slab, style: .continuous))
            .publicSurface(.well(radius: PublicRadius.slab))
            .sheet(item: $selection) { icon in
                StationIconSheet(preview: icon, active: $active)
            }
            .onAppear { active = UIApplication.shared.alternateIconName }
        }
    }
}

struct StationIconArt: View {
    let icon: StationIcon
    let side: CGFloat
    let dark: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: side * 0.225, style: .continuous)
        Image(icon.artwork, bundle: .main)
            .resizable()
            .environment(\.colorScheme, dark ? .dark : .light)
            .frame(width: side, height: side)
            .clipShape(shape)
            .overlay { shape.strokeBorder(PublicColor.white.opacity(0.13), lineWidth: 1) }
            .publicSurface(.slab(shape: .continuous(side * 0.225), contact: true))
            .accessibilityHidden(true)
    }
}
#endif
