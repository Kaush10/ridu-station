import StationCore
import StationDesignKit
import SwiftUI

extension Attribute {
    var tint: Color {
        switch self {
        case .physical: Color(hex: 0xF2C14E)
        case .fire: Color(hex: 0xFF5A36)
        case .ice: Color(hex: 0x7FD8FF)
        case .electric: Color(hex: 0x4F8CFF)
        case .ether: Color(hex: 0xFF4FB0)
        case .wind: Color(hex: 0x5CE0A0)
        default: PublicColor.muted
        }
    }
}

extension Rarity {
    var rarityLine: PublicRarity? {
        switch self {
        case .s: .s
        case .a: .a
        case .b: nil
        }
    }
}

struct EndgameArt: View {
    let url: URL?
    let name: String
    var tint: Color = PublicColor.muted
    var focus = UnitPoint(x: 0.5, y: 0.2)
    let radius: CGFloat
    var depth: CRTDepth = .strip
    var initials: PublicTextStyle = EndgameStyle.faceInitials
    /// Art already in hand, which an image renderer can draw where `AsyncImage` would stay empty.
    var image: Image?

    var body: some View {
        ZStack {
            RadialGradient(colors: [tint.opacity(0.34), tint.opacity(0.06)], center: UnitPoint(x: 0.5, y: 0.35),
                           startRadius: 0, endRadius: max(40, radius * 4))
            Text(Self.initials(of: name)).publicText(initials, color: tint.opacity(0.85))
            if let image {
                image.resizable().scaledToFill()
            } else {
                PublicRemoteImage(url, focus: focus)
            }
        }
        .clipShape(.rect(cornerRadius: radius))
        .crtGlass(radius: radius, depth: depth)
        .background(PublicColor.artGround, in: .rect(cornerRadius: radius))
        .accessibilityHidden(true)
    }

    static func initials(of name: String) -> String {
        let words = name.split(separator: " ").filter { $0.first?.isUppercase ?? false }
        return String(words.prefix(2).compactMap(\.first))
    }
}

struct EndgameFaceChip: View {
    let face: EndgameFace
    var size: CGFloat = 40
    var radius: CGFloat = 11

    var body: some View {
        EndgameArt(url: face.art, name: face.name, tint: face.attribute?.tint ?? PublicColor.muted, radius: radius,
                   initials: size < 34 ? EndgameStyle.faceInitialsSmall : EndgameStyle.faceInitials)
            .overlay(alignment: .bottom) {
                if let rarity = face.rarity?.rarityLine { RarityLine(rarity, height: 2) }
            }
            .clipShape(.rect(cornerRadius: radius))
            .frame(width: size, height: size)
    }
}

struct EndgameLineupFaces: View {
    let lineup: EndgameLineup

    var body: some View {
        HStack(spacing: 6) {
            ForEach(lineup.agents) { EndgameFaceChip(face: $0) }
            if let bangboo = lineup.bangboo {
                HStack(spacing: 5) {
                    Text("+").publicText(EndgameStyle.plus)
                    EndgameFaceChip(face: bangboo, size: 32, radius: 9)
                }
                .padding(.leading, 2)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(lineup.names + (lineup.bangboo.map { ", with \($0.name)" } ?? ""))
    }
}

nonisolated struct EndgameStarShape: Shape {
    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY + rect.height * 0.04)
        let outer = min(rect.width, rect.height) / 2
        let inner = outer * 0.46
        var path = Path()
        for point in 0..<10 {
            let radius = point.isMultiple(of: 2) ? outer : inner
            let angle = Double(point) * .pi / 5 - .pi / 2
            let vertex = CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
            if point == 0 { path.move(to: vertex) } else { path.addLine(to: vertex) }
        }
        path.closeSubpath()
        return path
    }
}

struct EndgameStars: View {
    let lit: Int
    var size: CGFloat = 14
    var spacing: CGFloat = 4

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(0..<Self.perBoss, id: \.self) { index in
                EndgameStarShape()
                    .fill(index < lit ? PublicColor.text : Color(rgba: 0xFFFFFF26))
                    .frame(width: size, height: size)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(lit) of \(Self.perBoss) stars")
    }

    static let perBoss = 3
}

struct EndgameRatingGlyph: View {
    let rating: ShiyuCycle.Rating?
    var style: PublicTextStyle = EndgameStyle.glyph

    var body: some View {
        Text(rating?.rawValue ?? "–")
            .publicText(style, color: color)
            .publicGlow(color.opacity(0.45), radius: 6)
            .lineLimit(1)
            .fixedSize()
            .accessibilityLabel(rating.map { "Rating \($0.rawValue)" } ?? "Not rated")
    }

    private var color: Color {
        switch rating {
        case .sPlus, .s: EndgameStyle.ratingS
        case .a: PublicColor.rankA
        case .b: EndgameStyle.ratingB
        case nil: PublicColor.muted
        }
    }
}

struct EndgameAssaultMark: View {
    var size: CGFloat = 44

    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [PublicColor.slabTop, EndgameStyle.keyBottom], startPoint: .top, endPoint: .bottom))
            Circle().strokeBorder(Color(rgba: 0xFFFFFF1F), lineWidth: 1)
            EndgameStarShape()
                .fill(LinearGradient(colors: [PublicColor.white, EndgameStyle.openSilver], startPoint: .top, endPoint: .bottom))
                .frame(width: size * 0.5, height: size * 0.5)
                .shadow(color: Color(rgba: 0xFFFFFF40), radius: 4)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct EndgameAttributeGlyph: View {
    let attribute: Attribute
    var size: CGFloat = 14

    var body: some View {
        Rectangle()
            .fill(attribute.tint)
            .frame(width: size * 0.62, height: size * 0.62)
            .rotationEffect(.degrees(45))
            .shadow(color: attribute.tint.opacity(0.5), radius: 3)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct EndgameTag<Icon: View>: View {
    let title: String
    let icon: Icon

    init(_ title: String, @ViewBuilder icon: () -> Icon) {
        self.title = title
        self.icon = icon()
    }

    var body: some View {
        HStack(spacing: 4) {
            icon.frame(width: 14, height: 14)
            Text(title).publicText(EndgameStyle.tag).lineLimit(1).fixedSize()
        }
        .padding(EdgeInsets(top: 2, leading: 4, bottom: 2, trailing: 7))
        .background(EndgameStyle.tagGround, in: .rect(cornerRadius: 6))
    }
}

struct EndgameFrontierStrip: View {
    let frontier: Int

    var body: some View {
        let count = ShiyuCycle.frontierCount
        EndgameWeightedRow(weights: (1...count).map { $0 == count ? Self.criticalShare : 1 }, spacing: 5) {
            ForEach(1...count, id: \.self) { number in
                let critical = number == count
                let lit = number <= frontier
                VStack(spacing: 5) {
                    cell(lit: lit, critical: critical)
                    Text(critical ? "\(number) · Critical" : "\(number)")
                        .publicText(critical && lit ? EndgameStyle.criticalLabel : EndgameStyle.cellLabel,
                                    color: lit ? nil : EndgameStyle.dim)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Frontier")
        .accessibilityValue("\(frontier) of \(count) cleared")
    }

    private static let criticalShare: CGFloat = 2.4

    private func cell(lit: Bool, critical: Bool) -> some View {
        Group {
            if lit {
                PublicSurface(shape: .rounded(4), paints: [.solid(critical ? PublicColor.lampGreenDim : PublicColor.lampGreen)],
                              shadows: [.inset(0, 1, 0, 0, 0xFFFFFF59), .inset(0, -5, 6, 0, 0x0000002E),
                                        .outer(0, 0, critical ? 8 : 6, 0, critical ? 0x39D35373 : 0x39D35359)])
            } else {
                PublicSurface(shape: .rounded(4), paints: [.solid(PublicColor.lampOff)],
                              shadows: [.inset(0, 0, 0, 1, 0xFFFFFF14)])
            }
        }
        .frame(height: 10)
    }
}

struct EndgameDeltaStack: View {
    let delta: EndgameDelta
    let format: EndgameFormat

    var body: some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text(EndgameFormat.signed(delta.amount))
                .publicText(EndgameStyle.delta, color: delta.amount < 0 ? PublicColor.down : PublicColor.up)
                .contentTransition(.numericText())
            Text("vs \(format.day(delta.since))").publicText(EndgameStyle.caption)
        }
        .accessibilityElement(children: .combine)
    }
}

struct EndgameWeightedRow: Layout {
    let weights: [CGFloat]
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let widths = widths(proposal.width ?? 320, count: subviews.count)
        let height = zip(subviews, widths).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }.max() ?? 0
        return CGSize(width: proposal.width ?? widths.reduce(0, +), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (subview, width) in zip(subviews, widths(bounds.width, count: subviews.count)) {
            subview.place(at: CGPoint(x: x + width / 2, y: bounds.minY), anchor: .top,
                          proposal: ProposedViewSize(width: width, height: nil))
            x += width + spacing
        }
    }

    private func widths(_ total: CGFloat, count: Int) -> [CGFloat] {
        let weights = (0..<count).map { $0 < self.weights.count ? self.weights[$0] : 1 }
        let unit = max(0, total - spacing * CGFloat(max(0, count - 1))) / max(1, weights.reduce(0, +))
        return weights.map { $0 * unit }
    }
}
