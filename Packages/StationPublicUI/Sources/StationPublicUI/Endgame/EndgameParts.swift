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
    var focus: UnitPoint = UnitPoint(x: 0.5, y: 0.2)
    var showsRarity = true

    var body: some View {
        EndgameArt(url: face.art, name: face.name, tint: face.attribute?.tint ?? PublicColor.muted, focus: focus,
                   radius: radius, initials: size < 34 ? EndgameStyle.faceInitialsSmall : EndgameStyle.faceInitials)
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
    var amberUnlit = false

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(0..<Self.perBoss, id: \.self) { index in
                EndgameStarShape()
                    .fill(index < lit ? PublicColor.text : (amberUnlit ? EndgameStyle.unlitStarAmber : EndgameStyle.unlitStarWhite))
                    .frame(width: size, height: size)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("\(lit) of \(Self.perBoss) stars")
    }

    static let perBoss = 3
}

struct EndgameChromaticStamp: View {
    let text: String
    let size: CGFloat
    var split: CGFloat = 2
    var tracking: CGFloat = 0.02

    var body: some View {
        let style = PublicTextStyle(size, .black, tracking: tracking, italic: true, color: PublicColor.white, maxScale: 1.05)
        ZStack {
            if split > 0 {
                Text(text)
                    .publicText(style, color: PublicColor.titleGlitchMagenta)
                    .offset(x: split)
                    .accessibilityHidden(true)
                Text(text)
                    .publicText(style, color: PublicColor.titleGlitchCyan)
                    .offset(x: -split)
                    .accessibilityHidden(true)
            }
            Text(text)
                .publicText(style)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct EndgameDotMatrixClock: View {
    let digits: String
    let caption: String

    var body: some View {
        VStack(spacing: 3) {
            EndgameDotMatrixGlyphs(text: digits)
                .frame(height: 34)
            Text(caption)
                .fixedPublicFont(.lcd(9.5, .medium))
                .tracking(1.14)
                .foregroundStyle(EndgameStyle.lcdSubInk)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(width: 118, height: 78)
        .background {
            PublicSurface(shape: .rounded(PublicRadius.instrument), paints: [.solid(PublicColor.lcdGlass)],
                          shadows: [.inset(0, 2, 3, 0, 0x000000E6), .inset(0, 0, 0, 1, 0xFFFFFF0D), .outer(0, 1, 0, 0, 0xFFFFFF12)])
                .equatable()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(digits), \(caption.lowercased())")
    }
}

private struct EndgameDotMatrixGlyphs: View, Equatable {
    let text: String

    private static let glyphs: [Character: [UInt8]] = [
        "0": [0b01110, 0b10001, 0b10011, 0b10101, 0b11001, 0b10001, 0b01110],
        "1": [0b00100, 0b01100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110],
        "2": [0b01110, 0b10001, 0b00001, 0b00110, 0b01000, 0b10000, 0b11111],
        "3": [0b01110, 0b10001, 0b00001, 0b00110, 0b00001, 0b10001, 0b01110],
        "4": [0b00010, 0b00110, 0b01010, 0b10010, 0b11111, 0b00010, 0b00010],
        "5": [0b11111, 0b10000, 0b11110, 0b00001, 0b00001, 0b10001, 0b01110],
        "6": [0b00110, 0b01000, 0b10000, 0b11110, 0b10001, 0b10001, 0b01110],
        "7": [0b11111, 0b00001, 0b00010, 0b00100, 0b01000, 0b01000, 0b01000],
        "8": [0b01110, 0b10001, 0b10001, 0b01110, 0b10001, 0b10001, 0b01110],
        "9": [0b01110, 0b10001, 0b10001, 0b01111, 0b00001, 0b00010, 0b01100],
        ":": [0b00000, 0b00100, 0b00100, 0b00000, 0b00100, 0b00100, 0b00000],
        "D": [0b11100, 0b10010, 0b10001, 0b10001, 0b10001, 0b10010, 0b11100],
        "H": [0b10001, 0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b10001],
        " ": [0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b00000],
    ]

    var body: some View {
        let chars = Array(text)
        let compact = chars.count > 5
        let dot: CGFloat = compact ? 2.6 : 3.2
        let step: CGFloat = compact ? 3.4 : 4.2
        let charGap: CGFloat = compact ? 2.6 : 4.0
        Canvas { context, size in
            func charWidth(_ ch: Character) -> CGFloat {
                if ch == ":" { return step * 2 }
                if ch == " " { return step * 1.4 }
                return step * 5
            }
            let totalWidth = chars.enumerated().reduce(CGFloat(0)) { acc, item in
                acc + charWidth(item.element) + (item.offset > 0 ? charGap : 0)
            }
            let xOrigin = (size.width - totalWidth) / 2
            let yOrigin = (size.height - step * 7) / 2
            var cursor = xOrigin
            var path = Path()
            for (index, ch) in chars.enumerated() {
                if index > 0 { cursor += charGap }
                if ch == ":" {
                    let dotX = cursor + (step * 2 - dot) / 2
                    for row in [1.6, 4.6] {
                        let rect = CGRect(x: dotX, y: yOrigin + row * step, width: dot, height: dot)
                        path.addRoundedRect(in: rect, cornerSize: CGSize(width: dot / 2, height: dot / 2))
                    }
                    cursor += step * 2
                    continue
                }
                if ch == " " {
                    cursor += step * 1.4
                    continue
                }
                if let rows = Self.glyphs[ch] {
                    for (rowIndex, bits) in rows.enumerated() {
                        for col in 0..<5 {
                            if (bits & (1 << (4 - col))) != 0 {
                                let rect = CGRect(x: cursor + CGFloat(col) * step,
                                                  y: yOrigin + CGFloat(rowIndex) * step,
                                                  width: dot, height: dot)
                                path.addRoundedRect(in: rect, cornerSize: CGSize(width: dot / 2, height: dot / 2))
                            }
                        }
                    }
                }
                cursor += step * 5
            }
            var glowing = context
            glowing.addFilter(.shadow(color: EndgameStyle.lcdDigitGlow, radius: 4))
            glowing.fill(path, with: .color(PublicColor.lcdInk))
        }
        .accessibilityHidden(true)
    }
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
                    EndgameSealedGlintSweep()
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
            let artWidth = size.width * (252.0 / 370.0)
            ZStack {
                monogram.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing).padding(.trailing, 32)
                artLayer(focus: UnitPoint(x: 0.5, y: 0.28))
                    .frame(width: artWidth, height: size.height)
                    .mask {
                        LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.38)],
                                       startPoint: .leading, endPoint: .trailing)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            }
        case .ceremony:
            ZStack {
                monogram
                artLayer(focus: UnitPoint(x: 0.5, y: 0.20))
                    .frame(width: max(0, size.width - 20), height: max(0, size.height - 30))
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
            }
        case .triptych:
            ZStack {
                monogram
                artLayer(focus: UnitPoint(x: 0.5, y: 0.24))
                    .frame(width: size.width + 120, height: max(0, size.height - 56))
                    .frame(width: size.width, height: size.height, alignment: .bottom)
            }
        case .thumbnail:
            ZStack {
                Text(EndgameArt.initials(of: name))
                    .publicText(EndgameStyle.faceInitialsSmall, color: palette.horizon.opacity(0.65))
                artLayer(focus: UnitPoint(x: 0.45, y: 0.20))
                    .scaleEffect(1.85, anchor: UnitPoint(x: 0.45, y: 0.22))
            }
        case .trophyHero:
            ZStack {
                monogram
                artLayer(focus: UnitPoint(x: 0.45, y: 0.22))
                    .frame(width: size.width, height: size.height)
            }
        }
    }

    @ViewBuilder private func artLayer(focus: UnitPoint) -> some View {
        if let image {
            image.resizable().scaledToFill()
        } else {
            PublicRemoteImage(url, focus: focus)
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
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            let period: Double = 2.4
            let phase = context.date.timeIntervalSinceReferenceDate
                .truncatingRemainder(dividingBy: period) / period
            let progress = max(0, min(1, phase * 1.45))
            GeometryReader { box in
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
                PublicRemoteImage(url, fit: true)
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
        Image(systemName: Self.symbol(for: attribute))
            .fixedPublicFont(.symbol(size * 0.85, .bold))
            .foregroundStyle(attribute.tint)
            .shadow(color: attribute.tint.opacity(0.45), radius: 2.5)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    private static func symbol(for attribute: Attribute) -> String {
        switch attribute {
        case .fire: "flame.fill"
        case .ice: "snowflake"
        case .electric: "bolt.fill"
        case .ether: "sparkles"
        case .physical: "burst.fill"
        case .wind: "wind"
        default: "diamond.fill"
        }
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
