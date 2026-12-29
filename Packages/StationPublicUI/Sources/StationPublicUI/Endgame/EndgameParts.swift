import StationCore
import StationDesignKit
import SwiftUI

extension Rarity {
    var rarityLine: PublicRarity? {
        switch self {
        case .s: .s
        case .a: .a
        case .b, .unknown: nil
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
    var knownSize: CGSize?

    var body: some View {
        ZStack {
            RadialGradient(colors: [tint.opacity(0.34), tint.opacity(0.06)], center: UnitPoint(x: 0.5, y: 0.35),
                           startRadius: 0, endRadius: max(40, radius * 4))
            Text(Self.initials(of: name)).publicText(initials, color: tint.opacity(0.85))
            if let image {
                image.resizable().scaledToFill()
            } else {
                PublicRemoteImage(url, focus: focus, knownSize: knownSize)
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
    var focus: UnitPoint = UnitPoint(x: 0.5, y: 0.2)
    var showsRarity = true

    var body: some View {
        EndgameArt(url: face.art, name: face.name, tint: face.attribute?.tint ?? PublicColor.muted, focus: focus,
                   radius: radius, initials: size < 34 ? EndgameStyle.faceInitialsSmall : EndgameStyle.faceInitials,
                   knownSize: CGSize(width: size, height: size))
            .overlay(alignment: .bottom) {
                if showsRarity, let rarity = face.rarity?.rarityLine { RarityLine(rarity, height: 2) }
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
                    EndgameFaceChip(face: bangboo, size: 32, radius: 9, focus: .center, showsRarity: false)
                }
                .padding(.leading, 2)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(lineup.names + (lineup.bangboo.map { ", with \($0.name)" } ?? ""))
    }
}

struct EndgameStars: View {
    let lit: Int
    var size: CGFloat = 14
    var spacing: CGFloat = 4

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(0..<Self.perBoss, id: \.self) { index in
                AssaultMedallion(earned: index < lit, size: size)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(lit) of \(Self.perBoss) stars")
    }

    static let perBoss = 3
}

struct EndgameDotMatrixClock: View {
    let digits: String
    let caption: String

    var body: some View {
        VStack(spacing: 3) {
            StationDotMatrix(text: digits, metrics: digits.count > 5 ? Self.compact : Self.regular, height: 34,
                             minWidth: Self.width, glow: EndgameStyle.lcdDigitGlow)
            Text(caption)
                .fixedPublicFont(.lcd(9.5, .medium))
                .tracking(1.14)
                .foregroundStyle(EndgameStyle.lcdSubInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(width: Self.width, height: 78)
        .background {
            PublicSurface(shape: .rounded(PublicRadius.instrument), paints: [.solid(PublicColor.lcdGlass)],
                          shadows: [.inset(0, 2, 3, 0, 0x000000E6), .inset(0, 0, 0, 1, 0xFFFFFF0D), .outer(0, 1, 0, 0, 0xFFFFFF12)])
                .equatable()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(digits), \(caption.lowercased())")
    }

    private static let width: CGFloat = 118
    private static let regular = StationDotMatrix.Metrics(dot: 3.2, step: 4.2, gap: 4.0, corner: 1.6)
    private static let compact = StationDotMatrix.Metrics(dot: 2.6, step: 3.4, gap: 2.6, corner: 1.3)
}

struct EndgameBossStage: View {
    enum LayoutMode {
        case card
        case ceremony(lightProgress: Double)
        case triptych
        case thumbnail(radius: CGFloat)
        case trophyHero
    }

    let url: URL?
    let name: String
    let weakness: Attribute?
    let mode: LayoutMode
    var image: Image?
    var sealedGlint = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let palette = EndgameStagePalette.forAttribute(weakness, hero: isHeroMode)
        GeometryReader { box in
            ZStack {
                backdrop(palette: palette, size: box.size)
                if case .ceremony(let lightProgress) = mode {
                    RadialGradient(
                        stops: [
                            .init(color: palette.cone.opacity(0.30 * lightProgress), location: 0),
                            .init(color: palette.cone.opacity(0.08 * lightProgress), location: 0.5),
                            .init(color: palette.cone.opacity(0), location: 0.8),
                        ],
                        center: UnitPoint(x: 0.5, y: 0),
                        startRadius: 0,
                        endRadius: box.size.height * 0.9
                    )
                }
                bossVisual(size: box.size, palette: palette)
                stageLighting(palette: palette, size: box.size)
                if sealedGlint && !reduceMotion {
                    VisibleActivity(pausesWhileScrolling: true) { running in
                        if running { EndgameSealedGlintSweep() } else { Color.clear }
                    }
                }
                glassOverlay
            }
            .frame(width: box.size.width, height: box.size.height)
            .clipped()
        }
        .accessibilityHidden(true)
    }

    private var isHeroMode: Bool {
        switch mode {
        case .ceremony, .trophyHero: true
        case .card, .triptych, .thumbnail: false
        }
    }

    @ViewBuilder private func backdrop(palette: EndgameStagePalette, size: CGSize) -> some View {
        switch mode {
        case .card:
            RadialGradient(
                stops: [
                    .init(color: palette.core, location: 0),
                    .init(color: palette.mid, location: 0.46),
                    .init(color: palette.deep, location: 1),
                ],
                center: UnitPoint(x: 0.26, y: 0.70),
                startRadius: 0,
                endRadius: max(size.width, size.height) * 0.95
            )
        case .ceremony(let lightProgress):
            RadialGradient(
                stops: [
                    .init(color: palette.core.opacity(0.6 + 0.4 * lightProgress), location: 0),
                    .init(color: palette.mid, location: 0.44),
                    .init(color: palette.deep, location: 1),
                ],
                center: UnitPoint(x: 0.50, y: 0.42),
                startRadius: 0,
                endRadius: max(size.width, size.height) * 0.82
            )
        case .triptych:
            RadialGradient(
                stops: [
                    .init(color: palette.core, location: 0),
                    .init(color: palette.mid, location: 0.50),
                    .init(color: palette.deep, location: 1),
                ],
                center: UnitPoint(x: 0.50, y: 0.70),
                startRadius: 0,
                endRadius: max(size.width, size.height) * 0.95
            )
        case .thumbnail:
            RadialGradient(
                stops: [
                    .init(color: palette.core, location: 0),
                    .init(color: palette.mid, location: 0.55),
                    .init(color: palette.deep, location: 1),
                ],
                center: UnitPoint(x: 0.40, y: 0.70),
                startRadius: 0,
                endRadius: max(size.width, size.height) * 0.9
            )
        case .trophyHero:
            RadialGradient(
                stops: [
                    .init(color: palette.core, location: 0),
                    .init(color: palette.mid, location: 0.46),
                    .init(color: palette.deep, location: 1),
                ],
                center: UnitPoint(x: 0.55, y: 0.34),
                startRadius: 0,
                endRadius: max(size.width, size.height) * 0.95
            )
        }
    }

    @ViewBuilder private func bossVisual(size: CGSize, palette: EndgameStagePalette) -> some View {
        let monogram = Text(EndgameArt.initials(of: name))
            .publicText(EndgameStyle.bossInitials, color: palette.horizon.opacity(0.28))
        switch mode {
        case .card:
            let artSize = CGSize(width: size.width * (252.0 / 370.0), height: size.height)
            ZStack {
                monogram.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing).padding(.trailing, 32)
                if let image {
                    image.resizable().scaledToFill()
                        .frame(width: artSize.width, height: artSize.height)
                        .mask {
                            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.38)],
                                           startPoint: .leading, endPoint: .trailing)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                } else {
                    PublicFramedImage(url, framing: "endgame.boss.card", fade: .endgameCard, knownSize: artSize,
                                      place: Self.fillPlacement(focus: UnitPoint(x: 0.5, y: 0.28))) { EmptyView() }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                }
            }
        case .ceremony:
            let artSize = CGSize(width: max(0, size.width - 20), height: max(0, size.height - 30))
            ZStack {
                monogram
                if let image {
                    image.resizable().scaledToFill()
                        .frame(width: artSize.width, height: artSize.height)
                        .mask {
                            LinearGradient(
                                stops: [
                                    .init(color: .clear, location: 0),
                                    .init(color: .black, location: 0.22),
                                    .init(color: .black, location: 0.78),
                                    .init(color: .clear, location: 1),
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                } else {
                    PublicFramedImage(url, framing: "endgame.boss.ceremony", fade: .endgameCeremony, knownSize: artSize,
                                      place: Self.fillPlacement(focus: UnitPoint(x: 0.5, y: 0.20))) { EmptyView() }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
            }
        case .triptych:
            let artSize = CGSize(width: size.width + 120, height: max(0, size.height - 56))
            ZStack {
                monogram
                artLayer(focus: UnitPoint(x: 0.5, y: 0.24), knownSize: artSize)
                    .frame(width: artSize.width, height: artSize.height)
                    .frame(width: size.width, height: size.height, alignment: .bottom)
            }
        case .thumbnail:
            ZStack {
                Text(EndgameArt.initials(of: name))
                    .publicText(EndgameStyle.faceInitialsSmall, color: palette.horizon.opacity(0.65))
                artLayer(focus: UnitPoint(x: 0.45, y: 0.20), knownSize: size)
                    .scaleEffect(1.85, anchor: UnitPoint(x: 0.45, y: 0.22))
            }
        case .trophyHero:
            ZStack {
                monogram
                artLayer(focus: UnitPoint(x: 0.45, y: 0.22), knownSize: size)
                    .frame(width: size.width, height: size.height)
            }
        }
    }

    @ViewBuilder private func artLayer(focus: UnitPoint, knownSize: CGSize? = nil) -> some View {
        if let image {
            image.resizable().scaledToFill()
        } else {
            PublicRemoteImage(url, focus: focus, knownSize: knownSize)
        }
    }

    nonisolated private static func fillPlacement(focus: UnitPoint) -> PublicFramedImage<EmptyView>.Place {
        { image, frame in
            guard image.width > 0, image.height > 0, frame.width > 0, frame.height > 0 else { return nil }
            let scale = max(frame.width / image.width, frame.height / image.height)
            let width = image.width * scale
            let height = image.height * scale
            return CGRect(x: (frame.width - width) * focus.x, y: (frame.height - height) * focus.y,
                          width: width, height: height)
        }
    }

    @ViewBuilder private func stageLighting(palette: EndgameStagePalette, size: CGSize) -> some View {
        switch mode {
        case .card:
            ZStack {
                RadialGradient(
                    stops: [
                        .init(color: palette.floor.opacity(0.55), location: 0),
                        .init(color: palette.floor.opacity(0.15), location: 0.45),
                        .init(color: palette.floor.opacity(0), location: 0.75),
                    ],
                    center: UnitPoint(x: 0.60, y: 1.0),
                    startRadius: 0,
                    endRadius: size.width * 0.65
                )
                .frame(height: 120)
                .frame(maxHeight: .infinity, alignment: .bottom)

                LinearGradient(
                    stops: [
                        .init(color: palette.deep.opacity(0.70), location: 0),
                        .init(color: palette.deep.opacity(0.40), location: 0.50),
                        .init(color: palette.deep.opacity(0), location: 1),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: min(size.width * 0.60, 220))
                .frame(maxWidth: .infinity, alignment: .leading)

                LinearGradient(
                    stops: [
                        .init(color: palette.horizon.opacity(0), location: 0),
                        .init(color: palette.horizon.opacity(0.70), location: 0.64),
                        .init(color: palette.horizon.opacity(0), location: 1),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(height: 2)
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
        case .ceremony:
            ZStack {
                RadialGradient(
                    stops: [
                        .init(color: palette.floor.opacity(0.55), location: 0),
                        .init(color: palette.floor.opacity(0.18), location: 0.45),
                        .init(color: palette.floor.opacity(0), location: 0.78),
                    ],
                    center: UnitPoint(x: 0.50, y: 1.0),
                    startRadius: 0,
                    endRadius: size.width * 0.65
                )
                .frame(height: 170)
                .frame(maxHeight: .infinity, alignment: .bottom)

                LinearGradient(
                    stops: [
                        .init(color: palette.deep.opacity(0), location: 0),
                        .init(color: palette.deep.opacity(0.70), location: 0.60),
                        .init(color: palette.deep.opacity(0.95), location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 150)
                .frame(maxHeight: .infinity, alignment: .bottom)

                LinearGradient(
                    stops: [
                        .init(color: palette.horizon.opacity(0), location: 0),
                        .init(color: palette.horizon.opacity(0.90), location: 0.50),
                        .init(color: palette.horizon.opacity(0), location: 1),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(height: 2)
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
        case .triptych:
            ZStack {
                RadialGradient(
                    stops: [
                        .init(color: palette.floor.opacity(0.50), location: 0),
                        .init(color: palette.floor.opacity(0), location: 0.70),
                    ],
                    center: UnitPoint(x: 0.5, y: 1.0),
                    startRadius: 0,
                    endRadius: size.width * 0.9
                )
                .frame(height: 130)
                .frame(maxHeight: .infinity, alignment: .bottom)

                LinearGradient(
                    stops: [
                        .init(color: palette.deep.opacity(0), location: 0),
                        .init(color: palette.deep.opacity(0.85), location: 0.75),
                        .init(color: palette.deep.opacity(0.92), location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 130)
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
        case .trophyHero:
            ZStack {
                RadialGradient(
                    stops: [
                        .init(color: palette.floor.opacity(0.40), location: 0),
                        .init(color: palette.floor.opacity(0), location: 0.75),
                    ],
                    center: UnitPoint(x: 0.60, y: 0.85),
                    startRadius: 0,
                    endRadius: size.width * 0.65
                )
                LinearGradient(
                    stops: [
                        .init(color: palette.deep.opacity(0.80), location: 0),
                        .init(color: palette.deep.opacity(0), location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 80)
                .frame(maxHeight: .infinity, alignment: .top)
            }
        case .thumbnail:
            EmptyView()
        }
    }

    @ViewBuilder private var glassOverlay: some View {
        switch mode {
        case .card:
            CRTGlass(radius: 0, depth: .card).equatable()
        case .ceremony:
            CRTGlass(radius: 0, depth: .hero).equatable()
        case .triptych:
            CRTGlass(radius: 0, depth: .card).equatable()
        case .trophyHero:
            CRTGlass(radius: 0, depth: .card).equatable()
        case .thumbnail(let radius):
            CRTGlass(radius: radius, depth: .strip).equatable()
        }
    }
}

private struct EndgameSealedGlintSweep: View {
    var body: some View {
        GeometryReader { box in
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                let period: Double = 2.4
                let phase = context.date.timeIntervalSinceReferenceDate
                    .truncatingRemainder(dividingBy: period) / period
                let progress = max(0, min(1, phase * 1.45))
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: PublicColor.amber.opacity(0.22), location: 0.5),
                        .init(color: .clear, location: 1),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: 96, height: box.size.height * 1.6)
                .rotationEffect(.degrees(18))
                .offset(x: -120 + (box.size.width + 240) * progress, y: -box.size.height * 0.3)
            }
        }
        .allowsHitTesting(false)
    }
}

struct EndgameRiduSticker: View {
    let url: URL?
    var image: Image?
    let size: CGFloat
    var shadowY: CGFloat = 10
    var shadowRadius: CGFloat = 9

    var body: some View {
        Group {
            if let image {
                image
                    .resizable()
                    .scaledToFit()
            } else if let url {
                PublicRemoteImage(url, fit: true, knownSize: CGSize(width: size, height: size))
            }
        }
        .frame(width: size, height: size)
        .shadow(color: PublicColor.black.opacity(0.70), radius: shadowRadius, y: shadowY)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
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
            Canvas { context, bounds in
                let side = size * 0.5
                let rect = CGRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2,
                                  width: side, height: side)
                var glow = context
                glow.addFilter(.shadow(color: Color(rgba: 0xFFFFFF40), radius: 4))
                glow.fill(AssaultSeal().path(in: rect), with: .linearGradient(
                    Gradient(colors: [PublicColor.white, EndgameStyle.openSilver]),
                    startPoint: CGPoint(x: rect.midX, y: rect.minY), endPoint: CGPoint(x: rect.midX, y: rect.maxY)
                ))
            }
            .padding(-12)
            .allowsHitTesting(false)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct EndgameAttributeGlyph: View {
    let attribute: Attribute
    var size: CGFloat = 14

    var body: some View {
        OfficialIcon(attribute, size: size).accessibilityHidden(true)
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
    var label: String?

    var body: some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text(EndgameFormat.signed(delta.amount))
                .publicText(EndgameStyle.delta, color: delta.amount < 0 ? PublicColor.down : PublicColor.up)
                .contentTransition(.numericText())
            Text(label ?? "vs \(format.day(delta.since))").publicText(EndgameStyle.caption)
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
