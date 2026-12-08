import StationDesignKit
import SwiftUI
#if os(iOS)
import UIKit
#endif

struct AccountLamp: View {
    let lamp: AccountBoard.Lamp
    var size: CGFloat = 6

    var body: some View {
        surface
            .frame(width: size, height: size)
            .animation(PublicMotion.light, value: lamp)
            .accessibilityHidden(true)
    }

    private var surface: PublicSurface {
        switch lamp {
        case .green: Self.lit(0x1FDC4AFF, glow: 0x39D3538C)
        case .amber: Self.lit(0xFFB020FF, glow: 0xFFB0208C)
        case .red: Self.lit(0xE8322AFF, glow: 0xE8322A8C)
        case .off: PublicSurface(shape: .capsule, paints: [.solid(PublicColor.unlit)],
                                 shadows: [.inset(0, 1, 1, 0, 0x000000BF)])
        }
    }

    private static func lit(_ color: UInt32, glow: UInt32) -> PublicSurface {
        PublicSurface(shape: .capsule, paints: [.solid(Color(rgba: color))],
                      shadows: [.inset(0, 1, 0, 0, 0xFFFFFF66), .outer(0, 0, 6, 0, glow)])
    }
}

struct AccountSection: View {
    let title: String
    var trailing: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title.uppercased())
                .publicText(PublicType.kicker)
                .accessibilityAddTraits(.isHeader)
            if let trailing {
                Spacer(minLength: 8)
                Text(trailing)
                    .publicText(PublicTextStyle(12.5, tabular: true, color: PublicColor.muted))
            }
        }
        .padding(EdgeInsets(top: 22, leading: 4, bottom: 8, trailing: 4))
    }
}

struct AccountList<Content: View>: View {
    var horizontalPadding: CGFloat = 12
    var verticalPadding: CGFloat = 0
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    if index > 0 { AccountHairline() }
                    row
                }
            }
        }
        .padding(.vertical, verticalPadding)
        .padding(.horizontal, horizontalPadding)
        .frame(maxWidth: .infinity)
        .publicSurface(.drawerGroup(radius: PublicRadius.instrument))
    }
}

struct AccountHairline: View {
    var body: some View {
        StationHairline()
    }
}

struct AccountRow<Trailing: View>: View {
    let title: String
    var titleColor = PublicColor.text
    let detail: String?
    var lamp: AccountBoard.Lamp?
    var height: CGFloat = 62
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).publicText(Self.title, color: titleColor)
                if let detail {
                    HStack(spacing: 6) {
                        if let lamp { AccountLamp(lamp: lamp) }
                        Text(detail).publicText(Self.detail).contentTransition(.opacity)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .padding(.vertical, 7)
        .frame(minHeight: height)
        .accessibilityElement(children: .combine)
    }

    static var title: PublicTextStyle { PublicTextStyle(15, .medium) }
    static var detail: PublicTextStyle { PublicTextStyle(12.5, tabular: true, color: PublicColor.muted) }
}

extension AccountRow where Trailing == EmptyView {
    init(title: String, titleColor: Color = PublicColor.text, detail: String?, lamp: AccountBoard.Lamp? = nil,
         height: CGFloat = 62) {
        self.init(title: title, titleColor: titleColor, detail: detail, lamp: lamp, height: height) { EmptyView() }
    }
}

struct AccountKeyStyle: ButtonStyle {
    enum Size {
        case row, capsule, slab(CGFloat)
    }

    let kind: PublicKeyKind
    var size = Size.row
    var label: Color?
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.stationSheetSurface) private var sheetSurface

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .publicText(style, color: label ?? (kind == .lit ? PublicColor.onLit : PublicColor.text))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, padding)
            .frame(maxWidth: fills ? .infinity : nil)
            .frame(height: height)
            .background {
                switch kind {
                case .metal: PublicSurface.metalKey(shape: shape).resolved(for: sheetSurface).equatable()
                case .lit: PublicSurface.litKey(shape: shape).equatable()
                }
            }
            .contentShape([.interaction, .accessibility], hitShape)
            .publicPressed(configuration.isPressed)
            .opacity(isEnabled ? 1 : 0.45)
            .sensoryFeedback(kind == .lit ? PublicHaptics.litKey : PublicHaptics.metalKey,
                             trigger: configuration.isPressed) { _, down in down }
    }

    private var hitShape: AnyShape {
        if case .row = size {
            AnyShape(PublicHitArea(vertical: (PublicMetric.tap - PublicMetric.keyCompact) / 2))
        } else if sheetSurface == .glass && kind == .metal {
            AnyShape(Capsule())
        } else {
            AnyShape(Rectangle())
        }
    }

    private var style: PublicTextStyle {
        switch size {
        case .row: PublicTextStyle(13, .semibold, maxScale: 1.3)
        case .capsule: PublicType.keyLabel
        case .slab(let height): height > 50 ? PublicTextStyle(16, .semibold) : PublicType.keyLabel
        }
    }

    private var shape: PublicShape {
        switch size {
        case .row: .continuous(10)
        case .capsule: .capsule
        case .slab: .continuous(14)
        }
    }

    private var height: CGFloat {
        switch size {
        case .row: PublicMetric.keyCompact
        case .capsule: PublicMetric.key
        case .slab(let height): height
        }
    }

    private var padding: CGFloat {
        if case .slab = size { 18 } else { 12 }
    }

    private var fills: Bool {
        if case .row = size { false } else { true }
    }
}

struct AccountPrivacyNotice: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(SettingsBoard.disclaimer)
                .publicText(PublicTextStyle(12.5, color: PublicColor.muted))
                .fixedSize(horizontal: false, vertical: true)
            Link(destination: SettingsBoard.privacyURL) {
                Text("Privacy Policy")
                    .publicText(PublicType.rowTitle)
                    .frame(minHeight: PublicMetric.tap)
            }
        }
    }
}

struct AccountKeyLabel: View {
    let title: String
    let symbol: String

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: symbol).fixedPublicFont(.symbol(14, .semibold))
            Text(title)
        }
    }
}

struct AccountAvatar: View {
    var avatarURL: URL? = nil
    let monogram: String
    var size: CGFloat = 64

    var body: some View {
        PublicRemoteImage(avatarURL) {
            ZStack {
                Circle().fill(PublicColor.artGround)
                Text(monogram).publicText(PublicTextStyle(size * 0.4, .bold, expanded: true, color: PublicColor.figureDim,
                                                          maxScale: 1))
            }
        }
        .frame(width: size, height: size)
        .crtGlass(radius: size / 2)
        .clipShape(Circle())
        .overlay { Circle().strokeBorder(PublicColor.black, lineWidth: 1) }
        .padding(1.5)
        .overlay { Circle().strokeBorder(PublicColor.white.opacity(0.22), lineWidth: 1.5) }
        .accessibilityHidden(true)
    }
}

struct AccountProxyWell<Trailing: View>: View {
    let title: String
    let detail: String
    let proxies: [AccountBoard.Proxy]
    let onSelect: (AccountBoard.Proxy) -> Void
    @ViewBuilder let trailing: Trailing

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).publicText(PublicType.rowTitle)
                    Text(detail).publicText(AccountRow<EmptyView>.detail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                trailing
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .frame(minHeight: 58)

            if !proxies.isEmpty {
                AccountHairline()
                    .padding(.horizontal, 8)
                    .padding(.bottom, 4)

                ForEach(proxies) { proxy in
                    AccountProxyRowTile(proxy: proxy) { onSelect(proxy) }
                }
            }
        }
        .padding(4)
        .frame(maxWidth: .infinity)
        .publicSurface(.drawerGroup(radius: PublicRadius.instrument))
    }
}

struct AccountProxyRowTile: View {
    let proxy: AccountBoard.Proxy
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                AccountLamp(lamp: proxy.isSelected ? .green : .off, size: 8)
                    .frame(width: 14)
                VStack(alignment: .leading, spacing: 2) {
                    Text(proxy.nickname).publicText(AccountRow<EmptyView>.title)
                    Text(proxy.subtitle)
                        .publicText(PublicTextStyle(12.5, tabular: true,
                                                    color: proxy.isSelected ? PublicColor.detail : PublicColor.muted))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if proxy.isSelected {
                    Text("Active")
                        .publicText(PublicTextStyle(13, .semibold, color: PublicColor.activeGreen, maxScale: 1.3))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(minHeight: 52)
            .background(proxy.isSelected ? PublicColor.sidebarSelection : .clear,
                        in: RoundedRectangle(cornerRadius: PublicRadius.lcd, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(proxy.isSelected ? .isSelected : [])
    }
}

struct AccountPrivacyRow: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .fixedPublicFont(.symbol(16, .semibold))
                .foregroundStyle(PublicColor.privacyIcon)
                .frame(width: 36, height: 36)
                .background {
                    PublicSurface(shape: .continuous(PublicRadius.iconWell),
                                  paints: [.solid(PublicColor.bezel)],
                                  shadows: [.inset(0, 1, 0, 0, 0xFFFFFF1F), .outer(0, 0, 0, 1, 0x000000FF)])
                        .equatable()
                }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).publicText(PublicType.rowTitle)
                Text(detail)
                    .publicText(PublicType.detail)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}

struct AccountChroniclePrivateHelp: View {
    @Binding var open: PublicAccountPage?
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let actions = typeSize.publicStacks
            ? AnyLayout(VStackLayout(spacing: 10))
            : AnyLayout(HStackLayout(spacing: 10))
        VStack(alignment: .leading, spacing: 10) {
            Text("Open Battle Chronicle on HoYoLAB, enable public game records in Settings, then try again.")
                .publicText(PublicTextStyle(12.5, color: PublicColor.detail))
                .fixedSize(horizontal: false, vertical: true)
            actions {
                Button { open = .verify } label: {
                    AccountKeyLabel(title: "Open Battle Chronicle", symbol: "safari")
                }
                .buttonStyle(AccountKeyStyle(kind: .lit, size: .capsule))
                Button { openURL(PublicWebPages.battleChronicleURL) } label: {
                    AccountKeyLabel(title: "Safari", symbol: "arrow.up.right")
                }
                .buttonStyle(AccountKeyStyle(kind: .metal, size: .capsule))
            }
        }
        .padding(.vertical, 12)
    }
}
