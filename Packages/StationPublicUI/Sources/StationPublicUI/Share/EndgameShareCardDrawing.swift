import Foundation
import StationCore
import StationDesignKit
import SwiftUI

/// Places an `EndgameShareCardModel` on its sheet.
nonisolated struct EndgameShareCardDrawing: Sendable {
    let card: EndgameShareCardModel
    let theme: ShareCardTheme

    private var title: ShareCardHeading { ShareCardHeading(text: card.title, size: 55) }

    var headings: [ShareCardHeading] {
        guard case .assault(let assault) = card.result else { return [title] }
        return [title] + assault.stages.flatMap(Self.titleLines)
    }

    var requests: [ShareCardArtwork.Request] {
        func request(_ url: URL?, _ points: CGFloat) -> ShareCardArtwork.Request? {
            url.map { .init(url: $0, pixels: Int(points * ShareCardRenderer.scale)) }
        }
        // Portraits are cropped to fill a square, so they need more than the square's own size.
        func faces(_ team: EndgameShareCardModel.Team?) -> [ShareCardArtwork.Request] {
            guard let team else { return [] }
            return (team.agents + [team.bangboo].compactMap(\.self)).compactMap { request($0.art, 96) }
        }
        switch card.result {
        case .assault(let assault):
            return assault.stages.flatMap { [request($0.art, 535), request($0.buffArt, 30)].compactMap(\.self) + faces($0.team) }
        case .shiyu(let shiyu):
            return shiyu.nodes.flatMap(\.sides).flatMap { faces($0.team) }
        }
    }

    func draw(_ pen: ShareCardPen) {
        masthead(pen)
        pen.box(CGRect(x: 22, y: 137, width: 916, height: 98), radius: theme.radius(18), theme.scoreScreen)
        switch card.result {
        case .assault(let assault):
            assaultTotals(pen, assault)
            for (index, stage) in assault.stages.enumerated() { self.stage(pen, stage, index: index) }
        case .shiyu(let shiyu):
            shiyuTotals(pen, shiyu)
            for (index, node) in shiyu.nodes.enumerated() { row(pen, node, y: 299 + CGFloat(index) * 131) }
        }
    }

    // MARK: Masthead

    private func masthead(_ pen: ShareCardPen) {
        let hasPlate = theme.isPrint || theme.skin == .titanium
        if hasPlate { pen.box(CGRect(x: 22, y: 58, width: 916, height: 68), radius: theme.radius(14), ShareCardTheme.black) }
        let dates: Color = switch theme.skin {
        case .interKnotPress: Color(rgba: ShareCardTheme.lime)
        case .titanium: theme.well.figure
        case .hardware, .crtBroadcast: theme.panel.figure
        }
        pen.heading(title, x: hasPlate ? 37 : 23, y: 58, width: 590)
        pen.text(card.dates, ShareCardTextStyle(18, 22, weight: 710, tracking: 0.07), .color(dates),
                 x: 630, y: 81, width: hasPlate ? 288 : 302, align: .trailing)
    }

    private func scoreLine(_ pen: ShareCardPen, label: String, score: String, x: CGFloat, width: CGFloat) {
        pen.text(label, ShareCardTextStyle(16, 20, weight: 700, tracking: 0.1), .color(theme.scoreInk), x: 44, y: 175, width: x - 48)
        pen.text(score, ShareCardTextStyle(62, 76, weight: 810, tracking: -0.04), .color(theme.scoreInk),
                 x: x, y: 147, width: width, glow: theme.scoreGlow)
    }

    // MARK: Deadly Assault

    private func assaultTotals(_ pen: ShareCardPen, _ assault: EndgameShareCardModel.Assault) {
        scoreLine(pen, label: "TOTAL", score: Self.number(assault.score), x: 122, width: 258)
        pen.cells(CGRect(x: 387, y: 167, width: 223, height: 38), count: assault.maxStars, lit: assault.stars,
                  theme.cell(theme.starLight), theme)
        pen.text("\(assault.stars) / \(assault.maxStars)", ShareCardTextStyle(31, 38, weight: 760),
                 .color(theme.isPrint ? theme.scoreInk : theme.well.accent), x: 627, y: 166, width: 101)
        guard let top = assault.top else { return }
        let pane = CGRect(x: 740, y: 154, width: 179, height: 64)
        if theme.isPrint {
            pen.box(pane, ShareCardTheme.black)
        } else {
            pen.pane(pane, radius: 14, ShareCardTheme.tag) {
                $0.box(CGRect(x: 22, y: 137, width: 916, height: 98), radius: 18, theme.scoreScreen)
            }
        }
        pen.text("TOP  \(top)", ShareCardTextStyle(27, 33, weight: 820, tracking: 0.01),
                 theme.isPrint ? .hex(ShareCardTheme.lime) : .color(PublicColor.white),
                 x: pane.minX + 8, y: pane.minY + 15, width: pane.width - 16, align: .center)
    }

    private func stage(_ pen: ShareCardPen, _ stage: EndgameShareCardModel.Stage, index: Int) {
        let look = theme.stageWindow
        let frame = CGRect(x: 22, y: 251 + CGFloat(index) * 326, width: 916, height: 312)
        guard pen.reaches(frame, by: 4) else { return }
        pen.box(frame, radius: look.frameRadius, look.frame)
        let screen = frame.insetBy(dx: look.inset, dy: look.inset)
        let glass = pen.clipped(to: screen, radius: look.screenRadius)
        backdrop(glass, stage, index: index, screen: screen)

        let white = ShareCardInk.color(PublicColor.white)
        // The thicker the frame, the further in everything on the glass sits.
        let push = look.inset - 7
        let left = frame.minX + push, top = frame.minY + push, foot = frame.minY - push
        func plate(_ rect: CGRect, radius: CGFloat, ink: UInt32) {
            if theme.isPrint {
                glass.box(rect, ink)
            } else {
                glass.pane(rect, radius: radius, ShareCardTheme.tag) { backdrop($0, stage, index: index, screen: screen) }
            }
        }
        let tag = CGRect(x: left + 29, y: top + 26, width: 124, height: 32)
        plate(tag, radius: 9, ink: ShareCardTheme.lime)
        glass.text("NTR  //  0\(index + 1)", ShareCardTextStyle(15, 18, weight: 650, tracking: 0.1),
                   theme.isPrint ? .hex(ShareCardTheme.black) : white, x: tag.minX, y: tag.minY + 7, width: tag.width, align: .center)
        if let buff = stage.buff {
            glass.box(CGRect(x: left + 164, y: top + 42, width: 74, height: 1), 0xFFFFFF70)
            let pane = CGRect(x: left + 250, y: top + 24, width: 211, height: 36)
            plate(pane, radius: 10, ink: ShareCardTheme.stock)
            let hasArt = glass.picture(stage.buffArt, in: CGRect(x: pane.minX + 6, y: pane.minY + 3, width: 30, height: 30))
            let x = pane.minX + (hasArt ? 43 : 14)
            glass.text(buff, ShareCardTextStyle(17, 21, weight: 660), theme.isPrint ? .hex(ShareCardTheme.black) : white,
                       x: x, y: pane.minY + 7, width: pane.maxX - 7 - x)
        }
        bossName(glass, stage, left: left + 27, top: top)
        lineup(glass, stage.team, at: CGPoint(x: left + 27, y: foot + 206))
        if theme.skin == .crtBroadcast { glass.ruler(CGRect(x: 512, y: frame.minY + 38, width: 373, height: 8), 0xB3FFC0FF) }
        score(glass, stage, at: CGPoint(x: frame.minX + 667 - push, y: foot + 181)) { backdrop($0, stage, index: index, screen: screen) }
    }

    /// The boss and the light behind it, under the picture tube's glass.
    private func backdrop(_ pen: ShareCardPen, _ stage: EndgameShareCardModel.Stage, index: Int, screen: CGRect) {
        pen.box(screen, ShareCardMaterial(paints: [Self.glow(index, theme.skin)]))
        if theme.isPrint {
            pen.halftone(CGRect(x: 351, y: screen.minY, width: 580, height: 298), 0x161412FF)
            pen.box(CGRect(x: 524, y: screen.minY + 21, width: 254, height: 254), radius: 127,
                    index % 3 == 2 ? ShareCardTheme.vermilion : ShareCardTheme.lime)
        }
        let art = CGRect(x: screen.minX + 380, y: screen.minY, width: 535, height: screen.height)
        if let boss = stage.art, pen.artwork[boss] != nil, pen.reaches(art) {
            var faded = pen.context
            faded.clipToLayer { mask in
                mask.fill(Path(art), with: .linearGradient(
                    Gradient(stops: [.init(color: .clear, location: 0), .init(color: PublicColor.black, location: 0.23)]),
                    startPoint: CGPoint(x: art.minX, y: art.midY), endPoint: CGPoint(x: art.maxX, y: art.midY)))
            }
            ShareCardPen(context: faded, visible: pen.visible, artwork: pen.artwork)
                .picture(boss, in: art, .cover(UnitPoint(x: 0.5, y: stage.artAnchor)))
        } else if !pen.artwork.expects(stage.art) {
            pen.text(String(stage.title.first?.prefix(1) ?? "").uppercased(), ShareCardTextStyle(200, 240, weight: 900),
                     .color(PublicColor.white.opacity(0.16)), x: 551, y: screen.midY - 120, width: 200, align: .center)
        }
        pen.box(screen, ShareCardMaterial(paints: [
            .blend(90, [(0x05040682, 0), (0x00000000, 0.68)]), .blend(0, [(0x030306A8, 0), (0x00000000, 0.47)]),
        ]))
        guard !theme.isPrint else { return }
        pen.box(screen, radius: theme.stageWindow.screenRadius, ShareCardTheme.pictureGlass)
        if theme.skin == .crtBroadcast {
            pen.box(screen, radius: theme.stageWindow.screenRadius, ShareCardMaterial(
                paints: [.blend(90, [(0x0B440D4F, 0), (0x45FF6B33, 1)])], shadows: [.inset(0, 0, 34, 0, 0x54FE7D66)]))
        }
    }

    private static func glow(_ index: Int, _ skin: ShareCardSkin) -> ShareCardPaint {
        switch skin {
        case .hardware, .titanium:
            let (core, edge): (UInt32, UInt32) = [(0xDB4820FF, 0x491A0EFF), (0x8B46C7FF, 0x301442FF), (0x1B75ECFF, 0x10234AFF)][index % 3]
            return .radial(.init(center: UnitPoint(x: 0.69, y: 0.65), extent: .fraction(0.8, 1.25),
                                 stops: ShareCardPaint.oklab([(core, 0), (edge, 0.49), (0x0A080DFF, 1)])))
        case .crtBroadcast:
            return .radial(.init(center: UnitPoint(x: 0.7, y: 0.6), extent: .circle,
                                 stops: ShareCardPaint.oklab([(0x61E698FF, 0), (0x103B1DFF, 0.42), (0x041308FF, 0.98)])))
        case .interKnotPress:
            let field: UInt32 = [0xFB3D1CFF, 0x183ACCFF, ShareCardTheme.lime][index % 3]
            return .linear(114, [(0x141412FF, 0), (0x141412FF, 0.47), (field, 0.47), (field, 1)])
        }
    }

    /// The name's lines as headings. A long second line is set smaller, so it ends before the score.
    private static func titleLines(_ stage: EndgameShareCardModel.Stage) -> [ShareCardHeading] {
        stage.title.enumerated().map { ShareCardHeading(text: $1, size: $0 > 0 && $1.count > 10 ? 44 : 52) }
    }

    private func bossName(_ pen: ShareCardPen, _ stage: EndgameShareCardModel.Stage, left: CGFloat, top: CGFloat) {
        let lines = Self.titleLines(stage)
        // One line takes the middle of the space two would fill.
        let first: CGFloat = lines.count > 1 ? 65 : 92
        if theme.isPrint {
            for (index, line) in lines.enumerated() {
                let name = min(pen.context.resolveSymbol(id: line)?.size.width ?? 0, Self.titleWidth)
                pen.box(CGRect(x: left - 20, y: top + first + 7 + CGFloat(index) * 55, width: name + 60, height: 53),
                        index == 0 ? ShareCardTheme.black : ShareCardTheme.cobalt)
            }
        }
        for (index, line) in lines.enumerated() {
            pen.heading(line, x: left, y: top + first + CGFloat(index) * 51, width: Self.titleWidth)
        }
    }

    private static let titleWidth: CGFloat = 580
    private static let starsPerBoss = 3

    private func lineup(_ pen: ShareCardPen, _ team: EndgameShareCardModel.Team?, at origin: CGPoint) {
        let well = CGRect(origin: origin, size: CGSize(width: 302, height: 80))
        pen.box(well, radius: theme.radius(17), ShareCardMaterial(paints: [.solid(0x07090BD6)], shadows: ShareCardMaterial.wellShadows,
                                                                  isTranslucent: true))
        guard let team else {
            pen.text("Team not recorded", ShareCardTextStyle(16, 20, weight: 590), .hex(0xC2C6CCFF),
                     x: well.minX, y: well.minY + 30, width: well.width, align: .center)
            return
        }
        for (index, agent) in team.agents.enumerated() {
            face(pen, agent, in: CGRect(x: well.minX + 10 + CGFloat(index) * 68, y: well.minY + 10, width: 60, height: 60), radius: 11)
        }
        guard let bangboo = team.bangboo else { return }
        pen.box(CGRect(x: well.minX + 216, y: well.minY + 18, width: 1, height: 44), 0xFFFFFF55)
        face(pen, bangboo, in: CGRect(x: well.minX + 228, y: well.minY + 16, width: 48, height: 48), radius: 24, isBangboo: true)
    }

    /// A portrait on its tile, with a bar in its rarity's colour. Bangboo are round and carry no bar.
    private func face(_ pen: ShareCardPen, _ face: EndgameShareCardModel.Face, in rect: CGRect, radius: CGFloat, isBangboo: Bool = false) {
        guard pen.reaches(rect, by: 16) else { return }
        pen.box(rect, radius: theme.radius(radius), Self.bed)
        if !pen.picture(face.art, in: rect, .cover(UnitPoint(x: 0.5, y: 0.2)), radius: theme.radius(radius)) {
            let size = rect.height * 0.42
            pen.text(String(face.name.prefix(1)), ShareCardTextStyle(size, rect.height, weight: 800), .hex(0xC2C6CCFF),
                     x: rect.minX, y: rect.minY, width: rect.width, align: .center)
        }
        guard !isBangboo, let rarity = face.rarity else { return }
        pen.box(CGRect(x: rect.minX + 5, y: rect.maxY - 4, width: rect.width - 10, height: 3), radius: theme.radius(1.5),
                rarity == .s ? 0xFFC353FF : 0xC86BFFFF)
    }

    private static let bed = ShareCardMaterial.slab([.blend(180, [(0x414652FF, 0), (0x171A21FF, 1)])])

    private func score(_ pen: ShareCardPen, _ stage: EndgameShareCardModel.Stage, at origin: CGPoint, over backdrop: (ShareCardPen) -> Void) {
        let pane = CGRect(origin: origin, size: CGSize(width: 221, height: 104))
        var ink = ShareCardInk.color(PublicColor.white)
        switch theme.skin {
        case .interKnotPress:
            pen.box(pane.offsetBy(dx: 7, dy: 9).divided(atDistance: 220, from: .minXEdge).slice, ShareCardTheme.vermilion)
            pen.box(pane, ShareCardTheme.lime)
            ink = .hex(ShareCardTheme.black)
        case .titanium:
            pen.box(pane.insetBy(dx: -3, dy: -3), radius: 21, ShareCardMaterial(paints: [ShareCardTheme.foilPaint]))
            pen.box(pane, radius: 18, ShareCardMaterial(paints: [.blend(150, [(0x364050FF, 0), (0x080A10FF, 0.6)])]))
            ink = .gradient(angle: 126, stops: ShareCardTheme.foil)
        case .hardware, .crtBroadcast:
            pen.pane(pane, radius: 18, .glass([.blend(145, [(0x1A171A75, 0), (0x09090BDC, 1)])]), over: backdrop)
        }
        for index in 0..<Self.starsPerBoss {
            star(pen, at: CGPoint(x: pane.minX + 98 + CGFloat(index) * 36, y: pane.minY + 12), isLit: index < stage.stars)
        }
        pen.text(Self.number(stage.score), ShareCardTextStyle(49, 60, weight: 820, tracking: -0.025), ink,
                 x: pane.minX + 2, y: pane.minY + 39, width: 201, align: .trailing)
    }

    private func star(_ pen: ShareCardPen, at origin: CGPoint, isLit: Bool) {
        var shape = Path()
        shape.addLines([(14, 1), (18, 10), (28, 11), (20, 18), (23, 28), (14, 22), (5, 28), (8, 18), (0, 11), (10, 10)]
            .map { CGPoint(x: origin.x + $0.0, y: origin.y + $0.1) })
        shape.closeSubpath()
        guard pen.reaches(shape.boundingRect) else { return }
        pen.context.fill(shape, with: .color(isLit ? theme.starInk : theme.isPrint ? Color(rgba: 0x12121238) : Color(rgba: 0xFFFFFF2B)))
    }

    // MARK: Shiyu Defense

    private func shiyuTotals(_ pen: ShareCardPen, _ shiyu: EndgameShareCardModel.Shiyu) {
        scoreLine(pen, label: shiyu.rating.map { "\($0.rawValue) RANK" } ?? "CLEARED",
                  score: "\(shiyu.cleared) / \(shiyu.nodes.count)", x: 158, width: 176)
        pen.cells(CGRect(x: 339, y: 167, width: 216, height: 37), count: shiyu.nodes.count, lit: shiyu.cleared,
                  theme.cell(ShareCardTheme.cellGreen), theme)
        let label = ShareCardTextStyle(14, 17, weight: 700, tracking: 0.08), time = ShareCardTextStyle(33, 40, weight: 790)
        let legend = ShareCardInk.color(theme.isPrint ? theme.scoreInk : theme.well.legend)
        let figure = ShareCardInk.color(theme.isPrint ? theme.scoreInk : theme.well.figure)
        pen.text("TOTAL TIME", label, legend, x: 598, y: 156, width: 151)
        pen.text(Self.clock(shiyu.seconds), time, figure, x: 597, y: 176, width: 162)
        pen.text("BEST NODE", label, legend, x: 772, y: 156, width: 153)
        pen.text(Self.clock(shiyu.bestSeconds), time, theme.isPrint ? figure : .color(theme.well.accent), x: 771, y: 176, width: 145)

        pen.text("CRITICAL FRONTIERS", ShareCardTextStyle(20, 24, weight: 760, tracking: 0.07), .color(theme.panel.figure),
                 x: 24, y: 255, width: 254)
        pen.ruler(CGRect(x: 285, y: 264, width: 452, height: 9), theme.rulerInk)
        pen.text("RANK   /   TIME", ShareCardTextStyle(16, 20, weight: 740, tracking: 0.08), .color(theme.panel.legend),
                 x: 740, y: 258, width: 190, align: .trailing)
    }

    private func row(_ pen: ShareCardPen, _ node: EndgameShareCardModel.Node, y: CGFloat) {
        let slab = CGRect(x: 22, y: y, width: 916, height: 119)
        guard pen.reaches(slab, by: 16) else { return }
        pen.box(slab, radius: theme.radius(21), theme.slab)
        nodeTile(pen, node, at: CGPoint(x: 33, y: y + 11))
        if node.sides.isEmpty {
            let well = CGRect(x: 143, y: y + 11, width: 672, height: 97)
            pen.box(well, radius: theme.radius(14), theme.recess)
            pen.text(node.isCleared ? "CLEARED" : "NOT CLEARED", ShareCardTextStyle(16, 20, weight: 700, tracking: 0.1),
                     .color(node.isCleared ? theme.well.figure : theme.well.legend), x: well.minX, y: y + 39, width: well.width, align: .center)
            pen.text(node.isCleared ? "HoYoLAB doesn’t keep this node’s teams" : "No clear this cycle", ShareCardTextStyle(15, 18, weight: 590),
                     .color(theme.well.legend), x: well.minX, y: y + 62, width: well.width, align: .center)
        }
        for (index, side) in node.sides.enumerated() {
            self.side(pen, side, number: index + 1, at: CGPoint(x: 143 + CGFloat(index) * 341, y: y + 11))
        }
        rank(pen, node, at: CGPoint(x: 827, y: y + 11))
    }

    private func nodeTile(_ pen: ShareCardPen, _ node: EndgameShareCardModel.Node, at origin: CGPoint) {
        let tile = CGRect(origin: origin, size: CGSize(width: 98, height: 97))
        pen.box(tile, radius: theme.radius(13), theme.nodeTile)
        pen.text("NODE", ShareCardTextStyle(14, 17, weight: 690, tracking: 0.12), .color(theme.nodeInks.legend),
                 x: tile.minX, y: tile.minY + 12, width: tile.width, align: .center)
        pen.text("0\(node.number)", ShareCardTextStyle(44, 54, weight: 830, tracking: -0.045), .color(theme.nodeInks.figure),
                 x: tile.minX, y: tile.minY + 26, width: tile.width, align: .center)
        let light: UInt32? = switch node.rating {
        case .sPlus: 0x6AFB97FF
        case .some: 0xFFB341FF
        case nil: node.isCleared ? ShareCardTheme.cellGreen : nil
        }
        let lamp = CGRect(x: tile.minX + 22, y: tile.minY + 82, width: 54, height: 3)
        if theme.isPrint {
            pen.box(lamp, light == nil ? 0x5A5A5AFF : ShareCardTheme.lime)
        } else if let light {
            pen.box(lamp, radius: 1.5, ShareCardMaterial(paints: [.solid(light)], shadows: [.outer(0, 0, 7, 0, 0xFFC76570)]))
        } else {
            pen.box(lamp, radius: 1.5, ShareCardTheme.cellOff)
        }
    }

    private func side(_ pen: ShareCardPen, _ side: EndgameShareCardModel.Side, number: Int, at origin: CGPoint) {
        let well = CGRect(origin: origin, size: CGSize(width: 331, height: 97))
        pen.box(well, radius: theme.radius(14), theme.recess)
        let hairline: UInt32 = theme.isPrint ? 0x15141255 : 0xFFFFFF55
        for (index, agent) in side.team.agents.enumerated() {
            face(pen, agent, in: CGRect(x: well.minX + 10 + CGFloat(index) * 55, y: well.minY + 24, width: 50, height: 50), radius: 11)
        }
        if let bangboo = side.team.bangboo {
            pen.box(CGRect(x: well.minX + 177, y: well.minY + 32, width: 1, height: 34), hairline)
            face(pen, bangboo, in: CGRect(x: well.minX + 189, y: well.minY + 29, width: 40, height: 40), radius: 20, isBangboo: true)
        }
        pen.box(CGRect(x: well.minX + 237, y: well.minY + 13, width: 1, height: 71), theme.isPrint ? hairline : 0xFFFFFF22)
        pen.text("SIDE \(number)", ShareCardTextStyle(13, 16, weight: 680, tracking: 0.09), .color(theme.well.legend),
                 x: well.minX + 241, y: well.minY + 22, width: 86, align: .center)
        pen.text(Self.clock(side.seconds), ShareCardTextStyle(23, 28, weight: 750, tracking: -0.02),
                 .color(theme.isPrint ? theme.well.figure : PublicColor.white),
                 x: well.minX + 240, y: well.minY + 44, width: 87, align: .center)
    }

    private func rank(_ pen: ShareCardPen, _ node: EndgameShareCardModel.Node, at origin: CGPoint) {
        let tile = CGRect(origin: origin, size: CGSize(width: 100, height: 97))
        let isTop = node.rating == .sPlus
        if theme.isPrint {
            pen.box(tile, node.rating == nil ? ShareCardMaterial.flat(0xD7CBB8FF) : .flat(ShareCardTheme.lime))
        } else {
            let core: UInt32 = isTop ? 0x30413CFF : node.rating == nil ? 0x1B1D21FF : 0x49320EFF
            pen.box(tile, radius: 14, .well([.radial(.init(center: .center, extent: .farthestCorner,
                                                           stops: ShareCardPaint.plain([(core, 0), (0x090908FF, 1)]))), .scanlines]))
        }
        let ink: ShareCardInk = theme.isPrint ? .hex(ShareCardTheme.black)
            : isTop ? .blend(180, [(0xFFFFFFFF, 0), (0xC8FFE1FF, 0.52), (0x6AE9BBFF, 0.54), (0xBDFFF1FF, 1)])
            : .blend(180, [(0xFFF5C4FF, 0), (0xFFDA79FF, 0.52), (0xF6A12EFF, 0.54), (0xFFFFB6FF, 1)])
        pen.text(node.rating?.rawValue ?? "–", ShareCardTextStyle(53, 65, weight: 1000, tracking: -0.075, isItalic: node.rating != nil),
                 node.rating == nil ? .color(theme.isPrint ? theme.well.legend : Color(rgba: 0xC2C6CCFF)) : ink,
                 x: tile.minX, y: tile.minY + 1, width: tile.width, align: .center)
        pen.text(Self.clock(node.seconds), ShareCardTextStyle(18, 22, weight: 710),
                 .color(theme.isPrint ? theme.scoreInk : isTop ? theme.phosphor : theme.well.accent),
                 x: tile.minX, y: tile.minY + 66, width: tile.width, align: .center)
    }

    // MARK: Words

    private static func number(_ value: Int) -> String {
        value.formatted(.number.locale(Locale(identifier: "en_US")))
    }

    /// "01:32", or a dash when the time wasn't read.
    private static func clock(_ seconds: Int?) -> String {
        guard let seconds else { return "–" }
        return "\(padded(seconds / 60)):\(padded(seconds % 60))"
    }

    private static func padded(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
}
