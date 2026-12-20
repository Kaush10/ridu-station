import StationDesignKit
import SwiftUI

/// The three shapes a card comes in.
nonisolated enum ShareCardFormat: Hashable, Sendable {
    case agent(ShareCardOrientation)
    case endgame

    var size: CGSize {
        switch self {
        case .agent(.portrait): CGSize(width: 864, height: 1552)
        case .agent(.landscape): CGSize(width: 1440, height: 810)
        case .endgame: CGSize(width: 960, height: 1280)
        }
    }
}

/// The casing every card shares: its body, the header with the player's name, and the footer with the wordmark.
nonisolated struct ShareCardChrome: Sendable {
    let theme: ShareCardTheme
    let format: ShareCardFormat
    let owner: ShareCardOwner
    let privacy: ShareCardPrivacy
    let footer: String?
    let wordmark: CGImage?

    private var size: CGSize { format.size }
    private var width: CGFloat { size.width }
    private var middle: CGFloat { size.width / 2 }
    static let radius: CGFloat = 32

    func draw(_ pen: ShareCardPen) {
        body(pen)
        header(pen)
        footer(pen)
    }

    // MARK: Body

    private func body(_ pen: ShareCardPen) {
        let card = CGRect(origin: .zero, size: size)
        pen.box(card, radius: theme.radius(Self.radius), theme.rim)
        if theme.isPrint {
            pen.halftone(card, 0xCCBFA0FF)
        } else {
            pen.box(card.insetBy(dx: theme.bodyInset, dy: theme.bodyInset), radius: 29, theme.body)
        }
        if theme.skin == .titanium { grain(pen) }
    }

    /// Fine scratches along the brushed metal, in a pattern that repeats every 200 points.
    private func grain(_ pen: ShareCardPen) {
        var scratches = Path()
        for index in 0..<Int((size.height / 3).rounded(.up)) {
            let y = 1 + CGFloat(index) * 3
            guard y > pen.visible.minY - 2, y < pen.visible.maxY + 2 else { continue }
            let x = CGFloat(index * 83 % 200)
            let length = size.width - 399 + CGFloat((199 + 129 * index) % 200)
            scratches.move(to: CGPoint(x: x, y: y))
            scratches.addLine(to: CGPoint(x: x + length, y: y))
        }
        pen.stroke(scratches, Color(rgba: 0x282E3C1C), StrokeStyle(lineWidth: 0.65))
    }

    // MARK: Header

    private func header(_ pen: ShareCardPen) {
        guard pen.reaches(CGRect(x: 0, y: 0, width: width, height: 64)) else { return }
        if theme.isPrint {
            pen.box(CGRect(x: 20, y: 16, width: 15, height: 31), ShareCardTheme.vermilion)
            pen.box(CGRect(x: 38, y: 16, width: 7, height: 31), ShareCardTheme.cobalt)
            pen.ruler(CGRect(x: width - 119, y: 19, width: 95, height: 24), theme.vent)
        } else {
            lamp(pen)
            vents(pen)
        }
        let uid = uidBox(pen)
        names(pen, until: (decorationStart ?? uid) - 18)
        decorations(pen)
    }

    private func lamp(_ pen: ShareCardPen) {
        pen.box(CGRect(x: 28, y: 27, width: 10, height: 10), radius: 5, ShareCardMaterial(paints: [.solid(theme.lamp)], shadows: [
            .inset(0, 1, 0, 0, 0xFFFFFFAA), .outer(0, 0, 0, 2, 0x0B0C0EFF), .outer(0, 0, 10, 0, theme.lamp & 0xFFFFFF00 | 0xAA),
        ]))
    }

    private func vents(_ pen: ShareCardPen) {
        let vent = ShareCardMaterial(paints: [.solid(theme.vent)],
                                     shadows: [.inset(0, 2, 2, 0, 0x000000AA), .outer(0, 1, 0, 0, 0xFFFFFF38)])
        for index in 0..<9 {
            pen.box(CGRect(x: width - 105 + CGFloat(index) * 8, y: 23, width: 4, height: 16), radius: 2, vent)
        }
    }

    /// Prints the UID when the player shows it, and returns where the header's free space ends.
    private func uidBox(_ pen: ShareCardPen) -> CGFloat {
        let right = width - (theme.skin == .crtBroadcast ? 132 : 134)
        guard privacy.showsUID else { return right }
        let line = "UID  \(ShareCardOwner.grouped(owner.uid))", style = ShareCardTextStyle(16, 20, weight: 650, tracking: 0.065)
        pen.text(line, style, .color(theme.panel.figure), x: right - 250, y: 21, width: 250, align: .trailing)
        return right - min(250, style.width(of: line))
    }

    private func names(_ pen: ShareCardPen, until end: CGFloat) {
        let nameStyle = ShareCardTextStyle(21, 26, weight: 800)
        let standingStyle = ShareCardTextStyle(16, 20, weight: 620, tracking: 0.025)
        let standing = owner.standing(privacy)
        let lead: String, line: String
        let start: CGFloat
        if theme.skin == .crtBroadcast {
            lead = "ON AIR  ·  CH 01"
            line = ([owner.nickname] + standing).joined(separator: Self.slash)
            pen.text(lead, nameStyle, .color(theme.panel.figure), x: 53, y: 18, width: 175)
            start = 228
        } else {
            lead = owner.nickname
            line = standing.joined(separator: Self.slash)
            let room = max(60, end - 53 - Self.nameGap - standingStyle.width(of: line))
            pen.text(lead, nameStyle, .color(theme.panel.figure), x: 53, y: 18, width: room)
            start = max(128, 53 + min(room, nameStyle.width(of: lead)) + Self.nameGap)
        }
        pen.text(line, standingStyle, .color(theme.panel.legend), x: start, y: 21, width: max(40, end - start))
    }

    private static let slash = "    /    "
    private static let nameGap: CGFloat = 25

    // MARK: Skin ornaments

    /// Where the header's ornaments begin, so a long name stops short of them.
    private var decorationStart: CGFloat? {
        switch (theme.skin, format) {
        case (.crtBroadcast, .agent(.landscape)): 520
        case (.crtBroadcast, .endgame): 530
        case (.interKnotPress, .agent(.landscape)): 460
        case (.interKnotPress, _): width - 540
        case (_, .agent(.landscape)): 656
        default: nil
        }
    }

    private func decorations(_ pen: ShareCardPen) {
        switch theme.skin {
        case .hardware, .titanium:
            if format == .agent(.landscape) { lightStrip(pen) }
        case .crtBroadcast:
            switch format {
            case .agent(.landscape):
                lightStrip(pen)
                colourBars(pen, x: 520, y: 21, bar: CGSize(width: 14, height: 21))
                pen.ruler(CGRect(x: 808, y: 25, width: 188, height: 13), 0xA1C29FFF)
            case .endgame: colourBars(pen, x: 530, y: 21, bar: CGSize(width: 12, height: 18))
            case .agent(.portrait): break
            }
        case .interKnotPress:
            let wide = format == .agent(.landscape)
            let swatch = wide ? CGSize(width: 35.5, height: 27) : CGSize(width: 26, height: 22)
            let left: CGFloat = wide ? 460 : width - 482, top: CGFloat = wide ? 17 : 19
            for (index, ink) in [ShareCardTheme.black, ShareCardTheme.vermilion, ShareCardTheme.lime, ShareCardTheme.cobalt].enumerated() {
                pen.box(CGRect(x: left + CGFloat(index) * swatch.width, y: top, width: swatch.width, height: swatch.height), ink)
            }
            if wide {
                registration(pen, x: 638, y: 20)
                registration(pen, x: 780, y: 20)
                hazard(pen, x: 821, y: 18)
            } else {
                registration(pen, x: width - 540, y: 19)
            }
        }
    }

    private func lightStrip(_ pen: ShareCardPen) {
        pen.box(CGRect(x: 656, y: 28, width: 128, height: 7), radius: 3.5, ShareCardMaterial(
            paints: [.solid(0x08090AFF)], shadows: [.inset(0, 2, 3, 0, 0x000000FF), .outer(0, 1, 0, 0, 0xFFFFFF40)]))
        pen.box(CGRect(x: 659, y: 30, width: 122, height: 3), radius: 1.5, ShareCardMaterial(
            paints: [.solid(theme.strip)], shadows: [.outer(0, 0, 9, 0, 0x39D353AA)]))
    }

    private func colourBars(_ pen: ShareCardPen, x: CGFloat, y: CGFloat, bar: CGSize) {
        let colours: [UInt32] = [0xF9F6CAFF, 0xFFCF43FF, 0x51E2D4FF, 0x44D86DFF, 0xD985D2FF, 0xFC604AFF, 0x6371F3FF]
        for (index, colour) in colours.enumerated() {
            pen.box(CGRect(x: x + CGFloat(index) * bar.width, y: y, width: bar.width, height: bar.height), colour)
        }
    }

    private func registration(_ pen: ShareCardPen, x: CGFloat, y: CGFloat) {
        var mark = Path()
        mark.move(to: CGPoint(x: x + 11, y: y))
        mark.addLine(to: CGPoint(x: x + 11, y: y + 22))
        mark.move(to: CGPoint(x: x, y: y + 11))
        mark.addLine(to: CGPoint(x: x + 22, y: y + 11))
        mark.addEllipse(in: CGRect(x: x + 4, y: y + 4, width: 14, height: 14))
        pen.stroke(mark, Color(rgba: 0x131412FF), StrokeStyle(lineWidth: 1.6))
    }

    private func hazard(_ pen: ShareCardPen, x: CGFloat, y: CGFloat) {
        let box = CGRect(x: x, y: y, width: 214, height: 25)
        var bars = Path()
        for index in 0..<15 {
            let left = x + 4 + CGFloat(index) * 13
            bars.move(to: CGPoint(x: left, y: box.maxY))
            bars.addLine(to: CGPoint(x: left + 14, y: box.minY))
        }
        pen.clipped(to: box, radius: 0).stroke(bars, Color(rgba: 0x151412FF), StrokeStyle(lineWidth: 7))
    }

    // MARK: Footer

    private func footer(_ pen: ShareCardPen) {
        let top = size.height - 41
        ornamentFooter(pen)
        let markLeft = width - 27.5 - Self.markWidth
        if let wordmark {
            pen.stencil(wordmark, in: CGRect(x: markLeft, y: size.height - 45.8, width: Self.markWidth, height: Self.markHeight),
                        theme.panel.figure)
        }
        if let footer {
            pen.text(footer, ShareCardTextStyle(16, 20, weight: 580, tracking: 0.02), .color(theme.panel.legend),
                     x: 28, y: top, width: (footerOrnamentStart ?? markLeft) - 28 - 12)
        }
    }

    private static let markWidth: CGFloat = 159
    private static let markHeight = markWidth * 130 / 842

    private var footerOrnamentStart: CGFloat? {
        switch theme.skin {
        case .hardware: nil
        case .crtBroadcast: middle - 151
        case .interKnotPress: middle - 104
        case .titanium: middle + screwShift - 167
        }
    }

    private var screwShift: CGFloat { format == .endgame ? 37 : 0 }

    private func ornamentFooter(_ pen: ShareCardPen) {
        switch theme.skin {
        case .hardware: break
        case .crtBroadcast: tuner(pen)
        case .interKnotPress:
            barcode(pen, x: middle - 104, y: size.height - 41)
            registration(pen, x: middle + 126, y: size.height - 39)
            for x in [-10, width - 10] {
                pen.box(CGRect(x: x, y: size.height - 40, width: 20, height: 20), radius: 10, 0x171718FF)
            }
        case .titanium:
            let centre = middle + screwShift
            screw(pen, x: centre - 167, y: size.height - 39)
            screw(pen, x: centre + 147, y: size.height - 39)
            pen.box(CGRect(x: centre - 126, y: size.height - 34, width: 252, height: 9), radius: 4.5, ShareCardMaterial(
                paints: [ShareCardTheme.foilPaint], shadows: [.inset(0, 1, 2, 0, 0x0B123989), .outer(0, 1, 0, 0, 0xFFFFFFFF)]))
        }
    }

    private func tuner(_ pen: ShareCardPen) {
        let dial = CGRect(x: middle - 151, y: size.height - 40, width: 302, height: 22)
        pen.box(dial, radius: 6, .well([.solid(0x08120DFF)]))
        pen.box(CGRect(x: dial.minX + 184, y: dial.minY + 1, width: 4, height: 20), ShareCardMaterial(
            paints: [.solid(0xFDBC45FF)], shadows: [.outer(0, 0, 6, 0, 0xFFB623FF)]))
        pen.ruler(CGRect(x: dial.minX + 10, y: dial.minY + 6, width: 282, height: 11), 0x96BE9DFF)
    }

    private func barcode(_ pen: ShareCardPen, x: CGFloat, y: CGFloat) {
        var line = Path()
        line.move(to: CGPoint(x: x, y: y + 12))
        line.addLine(to: CGPoint(x: x + 205, y: y + 12))
        pen.stroke(line, Color(rgba: 0x151412FF),
                   StrokeStyle(lineWidth: 24, dash: [2, 4, 1, 2, 5, 3, 1, 2, 3, 1, 1, 4, 3, 5, 6, 2]))
    }

    private func screw(_ pen: ShareCardPen, x: CGFloat, y: CGFloat) {
        pen.box(CGRect(x: x, y: y, width: 20, height: 20), radius: 10, ShareCardMaterial(
            paints: [.blend(130, [(0x474F59FF, 0), (0xFAFEFFFF, 0.49), (0x7B8792FF, 1)])],
            shadows: [.inset(0, 1, 2, 0, 0x11111166), .outer(0, 1, 1, 0, 0xFFFFFFFF), .outer(0, 0, 0, 1, 0x535D6999)]))
        guard pen.reaches(CGRect(x: x, y: y - 4, width: 20, height: 24)) else { return }
        var slot = pen.context
        slot.translateBy(x: x + 3, y: y + 9)
        slot.rotate(by: .degrees(-42))
        slot.fill(Path(roundedRect: CGRect(x: 0, y: 0, width: 14, height: 2), cornerRadius: 1), with: .color(Color(rgba: 0x303A44FF)))
    }
}
