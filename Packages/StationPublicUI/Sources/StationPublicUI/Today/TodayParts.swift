import StationDesignKit
import SwiftUI

/// Paper `1BVF-1`.
struct TodaySectionHeader: View {
    let title: String
    let trailing: Text?

    init(_ title: String, trailing: Text? = nil) {
        self.title = title
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .publicText(Self.title)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if let trailing {
                trailing
                    .publicText(PublicTextStyle(15, tabular: true, color: PublicColor.muted))
                    .lineLimit(1)
                    .contentTransition(.numericText())
            }
        }
        .padding(.horizontal, 4)
    }

    private static let title: PublicTextStyle = {
        var style = PublicType.sectionHeader
        style.tracking = -0.015
        return style
    }()
}

/// Paper `1BRM-1`.
struct TodaySlabRow<Socket: View, Trailing: View>: View {
    let title: String
    let detail: String
    var detailColor = PublicColor.muted
    let chevron: Bool
    @ViewBuilder let socket: Socket
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            socket.frame(width: 42, height: 42)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).publicText(PublicType.rowTitleLarge).lineLimit(1)
                Text(detail)
                    .publicText(PublicTextStyle(13, tabular: true, color: detailColor))
                    .lineLimit(1)
                    .contentTransition(.numericText())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
            if chevron {
                Image(systemName: "chevron.right")
                    .fixedPublicFont(.symbol(13, .semibold))
                    .foregroundStyle(PublicColor.faint)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 68)
        .contentShape(Rectangle())
    }
}

struct TodayRowFigure: View {
    let value: String
    let unit: String
    let caption: String
    var urgent = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .trailing, spacing: 1) {
            PublicFigure(value, unit: unit, style: PublicTextStyle(16, .bold, expanded: true, tabular: true, maxScale: 1.3),
                         unitStyle: PublicTextStyle(12, .medium, color: urgent ? PublicColor.amber.opacity(0.7) : PublicColor.text),
                         color: urgent ? PublicColor.amber : nil)
                .animation(PublicMotion.unlessReduced(PublicMotion.number, reduceMotion), value: value)
            Text(caption).publicText(PublicTextStyle(12, color: PublicColor.muted))
        }
        .frame(width: 52, alignment: .trailing)
        .accessibilityElement(children: .combine)
    }
}

/// Paper `1BS0-1`.
struct TodayMetalSocket: View {
    let symbol: String
    var tint = PublicColor.figureDim

    var body: some View {
        Image(systemName: symbol)
            .fixedPublicFont(.symbol(18, .medium))
            .foregroundStyle(tint)
            .frame(width: 42, height: 42)
            .background {
                PublicSurface(shape: .rounded(11), paints: [.vertical([(0x3A3D42FF, 0), (0x26282CFF, 0.55), (0x1D1F22FF, 1)])],
                              shadows: [.inset(0, 1, 0, 0, 0xFFFFFF2E), .inset(0, 0, 0, 1, 0xFFFFFF1A), .outer(0, 0, 0, 1, 0x000000FF)])
                    .equatable()
            }
            .accessibilityHidden(true)
    }
}

/// Paper `1BRN-1`.
struct TodayCRTSocket: View {
    let art: URL?
    let symbol: String
    var size: CGFloat = 42
    var radius: CGFloat = 11

    var body: some View {
        ZStack {
            PublicColor.artGround
            Image(systemName: symbol)
                .fixedPublicFont(.symbol(size * 0.43, .medium))
                .foregroundStyle(PublicColor.figureDim)
            if art != nil { PublicRemoteImage(art) }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: radius))
        .crtGlass(radius: radius, depth: .strip)
        .accessibilityHidden(true)
    }
}

struct TodayHairline: View {
    var inset: CGFloat = 68

    var body: some View {
        Rectangle().fill(PublicColor.hairline).frame(height: 1).padding(.leading, inset)
    }
}

struct TodayRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(PublicColor.white.opacity(configuration.isPressed ? 0.04 : 0))
            .animation(PublicMotion.press, value: configuration.isPressed)
    }
}

struct TodayCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.publicPressed(configuration.isPressed)
    }
}
