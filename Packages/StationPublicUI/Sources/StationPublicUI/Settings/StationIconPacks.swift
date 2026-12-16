#if os(iOS)
import StationDesignKit
import SwiftUI

struct StationIconPacks: View {
    let store: StationIconStore
    let current: StationIcon
    let dark: Bool
    let open: (StationIcon) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                StationIconHeading(title: "Icon packs", detail: "\(StationIcon.collection.count - 1) icons in \(StationIconPack.allCases.count) packs")
                Button { open(current) } label: {
                    StationIconArt(icon: current, side: 48, dark: dark).publicChromeSink()
                }
                .buttonStyle(PublicChromePressStyle(haptic: PublicHaptics.selection))
                .accessibilityLabel("\(current.name), on your Home Screen")
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12),
                                     count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 11) {
                ForEach(StationIconPack.allCases) { pack in
                    let icons = pack.icons
                    if icons.count >= 3, let first = icons.first {
                        Button { open(icons.first { $0 == current } ?? first) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                fan(icons)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(pack.title).publicText(PublicTextStyle(18, .semibold))
                                    Text("\(icons.count) icons · \(status(pack))")
                                        .publicText(PublicTextStyle(14, color: store.owns(pack) ? PublicColor.up : PublicColor.figureDim))
                                        .lineLimit(2).minimumScaleFactor(0.8)
                                }
                                .padding(.horizontal, 6)
                            }
                            .contentShape(Rectangle())
                            .publicChromeSink()
                        }
                        .buttonStyle(PublicChromePressStyle(haptic: PublicHaptics.selection))
                        .accessibilityIdentifier("public.icons.pack.\(pack.rawValue)")
                    }
                }
            }
            if let wake = StationIcon.collection.first, current != wake {
                Button { open(wake) } label: {
                    HStack(spacing: 14) {
                        StationIconArt(icon: wake, side: 46, dark: dark)
                        Text("Wake").publicText(PublicType.rowTitle)
                        Spacer()
                        Text("Always free").publicText(PublicType.detail)
                        Image(systemName: "chevron.right").foregroundStyle(PublicColor.detail)
                    }.padding(10).contentShape(Rectangle()).publicChromeSink()
                }
                .buttonStyle(PublicChromePressStyle(haptic: PublicHaptics.selection))
            }
        }.padding(.top, 8)
    }

    private func status(_ pack: StationIconPack) -> String {
        if store.devicePreview { return "Local" }
        if store.owns(pack) { return "Owned" }
        if store.pendingOffer == .pack(pack) { return "Pending" }
        return store.displayPrice(for: .pack(pack)) ?? "Preview"
    }

    private func fan(_ icons: [StationIcon]) -> some View {
        Color.clear.frame(height: 76)
            .overlay {
                GeometryReader { proxy in
                    let side = min(52, proxy.size.width * 0.37)
                    ZStack {
                        ForEach([1, 2, 0], id: \.self) { i in
                            let offset: CGFloat = i == 0 ? 0 : i == 1 ? -1 : 1
                            StationIconArt(icon: icons[i], side: side, dark: dark)
                                .rotationEffect(.degrees(offset * 13))
                                .offset(x: offset * side * 0.69, y: i == 0 ? -2 : 3)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background {
                EllipticalGradient(colors: [Color(rgba: dark ? icons[0].dark : icons[0].light).opacity(0.32), .clear],
                                   center: .center, startRadiusFraction: 0, endRadiusFraction: 0.75)
            }
            .clipShape(.rect(cornerRadius: PublicRadius.slab))
            .publicSurface(.well(radius: PublicRadius.slab))
    }
}

struct StationSupporter: View {
    let dark: Bool
    let owned: Int
    let icons = StationIconPack.allCases.flatMap(\.icons)

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Color.clear.frame(height: 336)
                .overlay {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(70), spacing: 12), count: 7), spacing: 12) {
                        ForEach(icons) { icon in
                            StationIconArt(icon: icon, side: 70, dark: dark)
                        }
                    }
                    .frame(width: 562)
                    .rotationEffect(.degrees(-12))
                    .accessibilityHidden(true)
                }
                .clipped()
                .overlay {
                    LinearGradient(colors: [PublicColor.artGround, .clear, .clear, .clear, PublicColor.artGround],
                                   startPoint: .top, endPoint: .bottom)
                }
                .padding(.horizontal, -PublicMetric.gutter)
            StationIconHeading(title: "Station Supporter",
                               detail: "All \(icons.count) icons across \(StationIconPack.allCases.count) packs. One purchase, no subscription.")
            VStack(alignment: .leading, spacing: 14) {
                Label("Includes future icon packs", systemImage: "square.stack.3d.up")
                if owned > 0 {
                    Text("You own \(owned) \(owned == 1 ? "pack" : "packs"). Previous purchases don’t reduce the Supporter price.")
                        .publicText(PublicType.detail)
                } else {
                    Label("Switch icons whenever you like", systemImage: "arrow.triangle.2.circlepath")
                }
            }
            .publicText(PublicTextStyle(16, .medium))
            .padding(.horizontal, 4)
        }
    }
}
#endif
