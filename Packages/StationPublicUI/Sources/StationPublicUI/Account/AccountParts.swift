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
        case .off: PublicSurface(shape: .capsule, paints: [.solid(PublicColor.unlit)], shadows: [])
        }
    }

    private static func lit(_ color: UInt32, glow: UInt32) -> PublicSurface {
        PublicSurface(shape: .capsule, paints: [.solid(Color(rgba: color))],
                      shadows: [.inset(0, 1, 0, 0, 0xFFFFFF66), .outer(0, 0, 6, 0, glow)])
    }
}

struct AccountSection: View {
    let title: String

    var body: some View {
        Text(title.uppercased())
            .publicText(PublicType.kicker)
            .padding(EdgeInsets(top: 22, leading: 4, bottom: 8, trailing: 4))
            .accessibilityAddTraits(.isHeader)
    }
}

struct AccountList<Content: View>: View {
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
        .padding(.horizontal, 12)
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
    let monogram: String
    var size: CGFloat = 64

    var body: some View {
        ZStack {
            Circle().fill(PublicColor.artGround)
            Text(monogram).publicText(PublicTextStyle(size * 0.4, .bold, expanded: true, color: PublicColor.figureDim,
                                                      maxScale: 1))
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

struct AccountSettingsNote: View {
    let note: String
    let showsSettingsLink: Bool
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(note)
                .publicText(AccountRow<EmptyView>.detail)
                .fixedSize(horizontal: false, vertical: true)
            if showsSettingsLink {
                Button { openSystemSettings() } label: {
                    Text("Open iOS Settings").publicHitOutset(vertical: 14)
                }
                .buttonStyle(.plain)
                .publicText(PublicTextStyle(12.5, .medium, color: PublicColor.detail))
            }
        }
        .padding(EdgeInsets(top: 8, leading: 4, bottom: 0, trailing: 4))
    }

    private func openSystemSettings() {
        #if os(iOS)
        if let url = URL(string: UIApplication.openSettingsURLString) {
            openURL(url)
        }
        #endif
    }
}

/// Two capsule keys side by side, stacked once their labels no longer fit.
struct AccountKeyPair<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.publicStacks ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        layout { content }
    }
}

struct AccountChroniclePrivateHelp: View {
    @Binding var open: PublicAccountPage?
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Open Battle Chronicle on HoYoLAB, enable public game records in Settings, then try again.")
                .publicText(PublicTextStyle(12.5, color: PublicColor.detail))
                .fixedSize(horizontal: false, vertical: true)
            AccountKeyPair {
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

struct AccountAboutSection: View {
    let compliance: AccountBoard.Compliance

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            AccountSection(title: "About & legal")
            AccountList {
                link(compliance.licenseTitle, detail: compliance.licenseDetail, to: compliance.sourceURL)
                link(compliance.privacyTitle, detail: compliance.privacyDetail, to: compliance.privacyURL)
                link("Third-party credits", detail: "Includes Zenless Zone Zero Wiki text under CC BY-SA 3.0",
                     to: compliance.noticesURL)
            }
            Text(compliance.disclaimer)
                .publicText(PublicTextStyle(12, color: PublicColor.muted))
                .fixedSize(horizontal: false, vertical: true)
                .padding(EdgeInsets(top: 10, leading: 4, bottom: 0, trailing: 4))
        }
    }

    private func link(_ title: String, detail: String, to url: URL) -> some View {
        Link(destination: url) {
            AccountRow(title: title, detail: detail) {
                Image(systemName: "arrow.up.right")
                    .fixedPublicFont(.symbol(13, .semibold))
                    .foregroundStyle(PublicColor.faint)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct AccountArchiveWarnings: View {
    @Environment(PublicStation.self) private var station

    var body: some View {
        if station.inputs.quarantinedArchive != nil {
            AccountRow(title: "Unreadable archive set aside", detail: "Import a JSON backup to restore your data.", lamp: .amber)
        }
        if station.writeError != nil {
            AccountRow(title: "Storage error", detail: "Ridu Station couldn't open or save the archive.", lamp: .red)
        }
    }
}
