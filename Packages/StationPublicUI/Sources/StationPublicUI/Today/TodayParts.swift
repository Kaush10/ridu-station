import StationDesignKit
import SwiftUI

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

struct TodayArrowLink: View {
    let title: String
    let destination: URL
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button {
            openURL(destination)
        } label: {
            HStack(spacing: 3) {
                Text(title)
                    .publicText(PublicTextStyle(12, .semibold, color: PublicColor.muted, maxScale: 1))
                Path { path in
                    path.move(to: CGPoint(x: 1.5, y: 6.5))
                    path.addLine(to: CGPoint(x: 6.5, y: 1.5))
                    path.addLines([CGPoint(x: 2.5, y: 1.5), CGPoint(x: 6.5, y: 1.5), CGPoint(x: 6.5, y: 5.5)])
                }
                .stroke(PublicColor.muted, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                .frame(width: 8, height: 8)
            }
            .frame(height: 12)
            .padding(16)
            .contentShape(Rectangle())
            .padding(-16)
        }
        .buttonStyle(TodayArrowLinkStyle())
        .accessibilityLabel(title)
    }
}

private struct TodayArrowLinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.45 : 1)
    }
}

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

struct TodayRowFigure: View, @MainActor Equatable {
    let value: String
    let unit: String
    let caption: String
    var urgent = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.value == rhs.value && lhs.unit == rhs.unit && lhs.caption == rhs.caption && lhs.urgent == rhs.urgent
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 1) {
            PublicFigure(value, unit: unit, style: Self.figureStyle,
                         unitStyle: urgent ? Self.urgentUnitStyle : Self.unitStyle,
                         color: urgent ? PublicColor.amber : nil)
                .animation(PublicMotion.unlessReduced(PublicMotion.number, reduceMotion), value: value)
            Text(caption).publicText(Self.captionStyle)
        }
        .frame(width: 52, alignment: .trailing)
        .accessibilityElement(children: .combine)
    }

    private static let figureStyle = PublicTextStyle(16, .bold, expanded: true, tabular: true, maxScale: 1.3)
    private static let unitStyle = PublicTextStyle(12, .medium, color: PublicColor.text)
    private static let urgentUnitStyle = PublicTextStyle(12, .medium, color: PublicColor.amber.opacity(0.7))
    private static let captionStyle = PublicTextStyle(12, color: PublicColor.muted)
}

struct TodayMetalSocket: View, @MainActor Equatable {
    let symbol: String
    var tint = PublicColor.figureDim

    var body: some View {
        Image(systemName: symbol)
            .fixedPublicFont(.symbol(18, .medium))
            .foregroundStyle(tint)
            .frame(width: 42, height: 42)
            .background { Self.surface.equatable() }
            .accessibilityHidden(true)
    }

    private static let surface = PublicSurface(
        shape: .rounded(11),
        paints: [.vertical([(0x3A3D42FF, 0), (0x26282CFF, 0.55), (0x1D1F22FF, 1)])],
        shadows: [.inset(0, 1, 0, 0, 0xFFFFFF2E), .inset(0, 0, 0, 1, 0xFFFFFF1A), .outer(0, 0, 0, 1, 0x000000FF)]
    )
}

enum TodaySurfaces {
    /// Stretchable 9-slice slab backing for Today cards, avoiding full-frame >4 MB raster fallbacks and sharing caps.
    static let slabBacking = PublicSlabBacking(cornerRadius: PublicRadius.slab)
    /// Shared recessed well surface (16 pt) used by Check-in and This week via `PublicMorphSurface` 9-slices.
    static let well16 = PublicSurface.well(radius: 16)
    /// Event rail card surface, drawn via `PublicMorphSurface` 9-slices instead of a 1.9 MB full-card raster.
    static let eventCard = PublicSurface(
        shape: .rounded(PublicRadius.banner),
        paints: [.vertical([(0x2C2E32FF, 0), (0x232528FF, 0.46), (0x1C1D20FF, 1)])],
        shadows: [.inset(0, 1, 0, 0, 0xFFFFFF33), .inset(0, 0, 0, 1, 0xFFFFFF14), .outer(0, 0, 0, 1, 0x000000FF)]
    )
}

struct TodayCRTSocket: View, @MainActor Equatable {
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
        StationHairline(leading: inset)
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
