import StationDesignKit
import SwiftUI

/// Paper `1BIN-1`.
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

/// Paper `1BII-1`.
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
        .publicSurface(.well(radius: PublicRadius.instrument))
    }
}

struct AccountHairline: View {
    var body: some View {
        PublicColor.hairline.frame(height: 1)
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
                case .metal: PublicSurface.metalKey(shape: shape).equatable()
                case .lit: PublicSurface.litKey(shape: shape).equatable()
                }
            }
            .contentShape(Rectangle())
            .publicPressed(configuration.isPressed)
            .opacity(isEnabled ? 1 : 0.45)
            .sensoryFeedback(kind == .lit ? PublicHaptics.litKey : PublicHaptics.metalKey,
                             trigger: configuration.isPressed) { _, down in down }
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

/// Paper `1BD5-1`.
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
