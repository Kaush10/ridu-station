import StationCore
import StationDesignKit
import SwiftUI

/// Places an `AgentShareCard` on its sheet.
nonisolated struct AgentShareCardDrawing: Sendable {
    let card: AgentShareCard
    let theme: ShareCardTheme
    let orientation: ShareCardOrientation
    let privacy: ShareCardPrivacy

    private var isWide: Bool { orientation == .landscape }

    var heading: ShareCardHeading { ShareCardHeading(text: card.name, size: isWide ? 81 : 109) }

    /// Landscape says where the numbers came from; portrait keeps its foot to the wordmark.
    var footer: String? { isWide ? card.provenance : nil }

    var requests: [ShareCardArtwork.Request] {
        func request(_ url: URL?, _ points: CGFloat) -> ShareCardArtwork.Request? {
            url.map { .init(url: $0, pixels: Int(points * ShareCardRenderer.scale)) }
        }
        return [
            request(card.art, 683), request(card.rarityArt, 57), request(card.attributeArt, 22), request(card.specialtyArt, 22),
            request(card.engine?.art, 75),
        ].compactMap(\.self)
            + card.sets.compactMap { request($0.art, 67) } + card.discs.compactMap { request($0?.art, 67) }
    }

    func draw(_ pen: ShareCardPen) {
        window(pen)
        training(pen)
        statTotals(pen)
        equipment(pen)
        discs(pen)
    }

    // MARK: Window

    private var frame: CGRect {
        isWide ? CGRect(x: 22, y: 64, width: 468, height: 534) : CGRect(x: 22, y: 64, width: 820, height: 516)
    }

    private func window(_ pen: ShareCardPen) {
        let look = theme.agentWindow
        let screen = frame.insetBy(dx: look.inset, dy: look.inset)
        // Everything on the glass keeps its distance from the screen's edge, so a thicker frame pushes it inwards.
        let push = look.inset - 7
        pen.box(frame, radius: look.frameRadius, look.frame)
        let glass = pen.clipped(to: screen, radius: look.screenRadius)
        scene(glass, screen: screen, push: push)
        if theme.isPrint {
            printBars(glass, screen: screen)
        } else {
            pen.box(screen, radius: look.screenRadius, theme.windowGlass)
        }
        if theme.skin == .crtBroadcast { brackets(glass, screen: screen) }
        identity(glass, screen: screen, push: push)
    }

    /// The agent in front of the dial, under the shades that hold the text.
    private func scene(_ pen: ShareCardPen, screen: CGRect, push: CGFloat) {
        pen.box(screen, ShareCardMaterial(paints: [theme.agentGlow]))
        let centre = CGPoint(x: (isWide ? 300 : 576) + push, y: (isWide ? 278 : 284) + push)
        let radius: CGFloat = isWide ? 239 : 245
        if theme.isPrint {
            pen.halftone(screen, 0x18131AFF)
            let disc = isWide ? CGRect(x: 128, y: 103, width: 335, height: 335) : CGRect(x: 400, y: 105, width: 343, height: 343)
            pen.box(disc, radius: disc.width / 2, ShareCardTheme.lime)
        } else {
            dial(pen, centre: centre, radius: radius)
        }
        if !pen.picture(card.art, in: artPlace.offsetBy(dx: push, dy: push), .cover(.center)) { monogram(pen, around: centre) }
        if theme.isPrint {
            pen.box(screen, ShareCardMaterial(paints: [.blend(0, [(0x101015D9, 0), (0x00000000, 0.35)])]))
        } else {
            pen.box(screen, ShareCardMaterial(paints: [
                .blend(90, [(0x00000059, 0), (0x00000000, 0.57)]),
                .blend(0, [(0x050505ED, 0), (0x06060370, 0.23), (0x00000000, 0.44)]),
            ]))
        }
    }

    private var artPlace: CGRect {
        switch orientation {
        case .portrait: CGRect(x: 235, y: 67, width: 609, height: 840)
        // With no grade tile to stand beside, the agent steps back and shows in full.
        case .landscape: card.isGraded ? CGRect(x: 0, y: 74, width: 537, height: 741) : CGRect(x: 17, y: 74, width: 467, height: 644)
        }
    }

    private func dial(_ pen: ShareCardPen, centre: CGPoint, radius: CGFloat) {
        func ring(_ fraction: CGFloat, _ opacity: CGFloat, _ style: StrokeStyle) {
            let reach = radius * fraction
            var circle = Path()
            circle.addArc(center: centre, radius: reach, startAngle: .zero, endAngle: .degrees(360), clockwise: false)
            pen.stroke(circle, theme.ring.opacity(opacity), style)
        }
        ring(0.97, 0.5, StrokeStyle(lineWidth: 1))
        ring(0.912, 0.65, StrokeStyle(lineWidth: 13, dash: [2, 7]))
        ring(0.88, 0.32, StrokeStyle(lineWidth: 2))
        ring(0.7, 0.45, StrokeStyle(lineWidth: 1))
    }

    /// Stands in for a portrait that never arrived.
    private func monogram(_ pen: ShareCardPen, around centre: CGPoint) {
        let style = ShareCardTextStyle(220, 260, weight: 900, tracking: -0.05)
        let ink = theme.isPrint ? ShareCardInk.hex(ShareCardTheme.black) : .color(theme.ring.opacity(0.35))
        pen.text(String(card.name.prefix(1)).uppercased(), style, ink, x: centre.x - 160, y: centre.y - 130, width: 320, align: .center)
    }

    /// The press finish sets every caption on a block of ink.
    private func printBars(_ pen: ShareCardPen, screen: CGRect) {
        if isWide {
            pen.box(CGRect(x: 43, y: 85, width: 140, height: 86), ShareCardTheme.black)
        } else {
            pen.box(CGRect(x: 43, y: 85, width: 324, height: 52), ShareCardTheme.black)
        }
        let name = pen.context.resolveSymbol(id: heading)?.size.width ?? 0
        let nameRight = nameBox.minX + min(name, nameBox.width) + (isWide ? 71 : 80)
        pen.box(CGRect(x: screen.minX, y: nameBox.minY - 4, width: nameRight - screen.minX, height: traitTop - nameBox.minY + 4),
                ShareCardTheme.black)
        let traits = traitRuns(pen).last.map { $0.right + 25 } ?? screen.minX
        pen.box(CGRect(x: screen.minX, y: traitTop, width: max(traits - screen.minX, 0), height: screen.maxY - traitTop),
                ShareCardTheme.cobalt)
        pen.box(CGRect(x: screen.minX, y: nameBox.minY - 7, width: nameRight - screen.minX + 5, height: 5), ShareCardTheme.vermilion)
    }

    private func brackets(_ pen: ShareCardPen, screen: CGRect) {
        let box = CGRect(x: screen.minX + 12, y: 176, width: screen.width - 24, height: 144)
        // The outer half of each line falls outside the box and is cut, except down the right side.
        var pen = pen
        pen.context.clip(to: Path(box))
        var marks = Path()
        for (corner, x, y) in [(CGPoint(x: box.minX, y: box.minY), 18.0, 24.0), (CGPoint(x: box.minX, y: box.maxY), 18, -24),
                               (CGPoint(x: box.maxX - 1, y: box.minY), -18, 24), (CGPoint(x: box.maxX - 1, y: box.maxY), -18, -24)] {
            marks.move(to: CGPoint(x: corner.x, y: corner.y + y))
            marks.addLine(to: corner)
            marks.addLine(to: CGPoint(x: corner.x + x, y: corner.y))
        }
        pen.stroke(marks, Color(rgba: 0x9BFFB6CC), StrokeStyle(lineWidth: 2))
    }

    // MARK: Identity

    /// The name's line box.
    private var nameBox: CGRect {
        let push = theme.agentWindow.inset - 7
        return isWide ? CGRect(x: 47 + push, y: 457 - push, width: 410 - 2 * push, height: 99)
            : CGRect(x: 52 + push, y: 407 - push, width: 760 - 2 * push, height: 133)
    }

    private var traitTop: CGFloat { (isWide ? 544 : 526) - (theme.agentWindow.inset - 7) }

    private func identity(_ pen: ShareCardPen, screen: CGRect, push: CGFloat) {
        let white = ShareCardInk.color(PublicColor.white)
        let tag = CGRect(x: 52 + push, y: 95 + push, width: 118, height: 32)
        plate(pen, tag, radius: 9, screen: screen, push: push)
        pen.text(card.number.map { "AGT  //  \($0 < 10 ? "0" : "")\($0)" } ?? "AGENT",
                 ShareCardTextStyle(15, 18, weight: 650, tracking: 0.1), theme.isPrint ? .hex(ShareCardTheme.black) : white,
                 x: tag.minX, y: tag.minY + 7, width: tag.width, align: .center)
        let standing = "LV \(card.level)  ·  M\(card.mindscape)"
        let standingStyle = ShareCardTextStyle(15, 18, weight: 710, tracking: 0.05)
        if isWide {
            pen.box(CGRect(x: 55 + push, y: 162 + push, width: 111, height: 1), 0xFFFFFF80)
            pen.text(standing, standingStyle, white, x: 61 + push, y: 135 + push, width: 150)
        } else {
            pen.box(CGRect(x: 178 + push, y: 111 + push, width: 36, height: 1), 0xFFFFFF80)
            pen.text(standing, standingStyle, white, x: 224 + push, y: 102 + push, width: 150)
        }
        rank(pen, at: CGRect(x: (isWide ? 406 : 758) - push, y: 88 + push, width: 57, height: 57))
        if let grade = card.grade {
            gradeTile(pen, grade, at: CGPoint(x: (isWide ? 50 : 58) + push, y: isWide ? 328 - push : 198 + push))
        }
        pen.heading(heading, x: nameBox.minX, y: nameBox.minY, width: nameBox.width)
        for run in traitRuns(pen) {
            pen.picture(run.art, in: CGRect(x: run.left, y: traitTop, width: 22, height: 22))
            pen.text(run.name, Self.traitStyle, white, x: run.textLeft, y: traitTop, width: run.right - run.textLeft + 1)
        }
    }

    private static let traitStyle = ShareCardTextStyle(18, 22, weight: 650)

    private struct TraitRun {
        let name: String
        let art: URL?
        let left: CGFloat
        let textLeft: CGFloat
        let right: CGFloat
    }

    /// Attribute then specialty, each after its icon; a missing icon gives its place back.
    private func traitRuns(_ pen: ShareCardPen) -> [TraitRun] {
        var left = 55 + theme.agentWindow.inset - 7
        return [(card.attribute, card.attributeArt, 28.0), (card.specialty, card.specialtyArt, 29)].compactMap { name, art, lead in
            guard let name else { return nil }
            let textLeft = pen.artwork.expects(art) ? left + lead : left
            let run = TraitRun(name: name, art: art, left: left, textLeft: textLeft, right: textLeft + Self.traitStyle.width(of: name))
            left = run.right + 22
            return run
        }
    }

    private func plate(_ pen: ShareCardPen, _ rect: CGRect, radius: CGFloat, screen: CGRect, push: CGFloat) {
        if theme.isPrint {
            pen.box(rect, ShareCardTheme.lime)
        } else {
            pen.pane(rect, radius: radius, ShareCardTheme.tag) { behind in
                scene(behind, screen: screen, push: push)
                behind.box(screen, theme.windowGlass)
            }
        }
    }

    private func rank(_ pen: ShareCardPen, at rect: CGRect) {
        guard let rarity = card.rarity, !pen.picture(card.rarityArt, in: rect) else { return }
        let coin = rect.insetBy(dx: 7, dy: 7)
        pen.box(coin, radius: theme.radius(11), ShareCardMaterial(paints: [.solid(rarity == .s ? 0xFFB400FF : 0xC86BFFFF)],
                                                                  shadows: [.outer(0, 2, 6, 0, 0x00000080)]))
        pen.text(rarity.rawValue, ShareCardTextStyle(32, 43, weight: 900, isItalic: true), .hex(0x0B0B0BFF),
                 x: coin.minX, y: coin.minY, width: coin.width, align: .center)
    }

    private func gradeTile(_ pen: ShareCardPen, _ grade: AgentShareCard.Grade, at origin: CGPoint) {
        let rim = CGRect(origin: origin, size: CGSize(width: 165, height: 121))
        let face = rim.insetBy(dx: 2, dy: 2)
        pen.box(rim, radius: theme.radius(21), theme.grade.rim)
        pen.box(face, radius: theme.radius(19), theme.grade.face)
        pen.text("BUILD GRADE", ShareCardTextStyle(12, 15, weight: 760, tracking: 0.14), .color(theme.grade.label),
                 x: face.minX, y: face.minY + 10, width: face.width, align: .center)
        pen.text(grade.tier.rawValue, ShareCardTextStyle(55, 67, weight: 1000, tracking: -0.065), theme.gradeInk(grade.tier),
                 x: face.minX, y: face.minY + 21, width: face.width, align: .center)
        pen.text("\(grade.rolls) rolls", ShareCardTextStyle(15, 18, weight: 680), .color(theme.grade.rolls),
                 x: face.minX, y: face.minY + 88, width: face.width, align: .center)
    }

    // MARK: Training

    private func training(_ pen: ShareCardPen) {
        let slab = isWide ? CGRect(x: 22, y: 614, width: 468, height: 138) : CGRect(x: 22, y: 595, width: 820, height: 128)
        pen.box(slab, radius: theme.radius(20), theme.slab)
        meter(pen, "Mindscape   M\(card.mindscape)", lit: card.mindscape, x: 36)
        meter(pen, "Core   \(card.coreName)", lit: card.coreUpgrades, x: isWide ? 261 : 437)
        let pitch: CGFloat = isWide ? 75 : 401.0 / 3
        for (index, skill) in card.skills.enumerated() {
            let cell = isWide ? CGRect(x: 35 + CGFloat(index) * pitch, y: 679, width: 68, height: 61)
                : CGRect(x: 35 + CGFloat(index) * pitch, y: 660, width: 380.0 / 3, height: 51)
            pen.box(cell, radius: theme.radius(11), theme.recess)
            pen.text(skill.name, isWide ? ShareCardTextStyle(13, 16, weight: 580) : ShareCardTextStyle(14, 17, weight: 580),
                     .color(theme.well.legend), x: cell.minX, y: cell.minY + 5, width: cell.width, align: .center)
            pen.text(skill.level, isWide ? ShareCardTextStyle(24, 29, weight: 790) : ShareCardTextStyle(21, 26, weight: 790),
                     .color(skill.isCore ? theme.phosphor : theme.well.figure),
                     x: cell.minX, y: cell.minY + (isWide ? 25 : 21), width: cell.width, align: .center)
        }
    }

    private func meter(_ pen: ShareCardPen, _ title: String, lit: Int, x: CGFloat) {
        let well = isWide ? CGRect(x: x, y: 626, width: 215, height: 44) : CGRect(x: x, y: 607, width: 391, height: 44)
        pen.box(well, radius: theme.radius(11), theme.recess)
        pen.text(title, isWide ? ShareCardTextStyle(14, 17, weight: 680) : ShareCardTextStyle(16, 20, weight: 680),
                 .color(theme.well.figure), x: well.minX + 11, y: well.minY + 13, width: isWide ? 113 : 200)
        let cells = isWide ? CGRect(x: x + 126, y: 636, width: 80, height: 24) : CGRect(x: x + 217, y: 617, width: 164, height: 24)
        pen.cells(cells, count: 6, lit: lit, theme.cell(ShareCardTheme.cellGreen), theme)
    }

    // MARK: Stats

    private func statTotals(_ pen: ShareCardPen) {
        let screen = isWide ? CGRect(x: 506, y: 64, width: 314, height: 410) : CGRect(x: 22, y: 739, width: 468, height: 236)
        pen.box(screen, radius: theme.radius(20), theme.statScreen)
        if theme.isPrint { pen.box(CGRect(x: screen.minX, y: screen.minY, width: screen.width, height: 38), ShareCardTheme.cobalt) }
        pen.text("STAT TOTALS", ShareCardTextStyle(14, 17, weight: 720, tracking: 0.12),
                 .color(theme.isPrint ? PublicColor.white : theme.well.legend),
                 x: screen.minX + 18, y: screen.minY + (theme.isPrint ? 10 : 15), width: isWide ? 278 : 180)
        isWide ? statRows(pen) : statGrid(pen, screen)
    }

    private func statRows(_ pen: ShareCardPen) {
        for (index, stat) in card.leadStats.enumerated() {
            let y = 108 + CGFloat(index) * 48
            pen.box(CGRect(x: 524, y: y, width: 278, height: 1), theme.rule)
            pen.text(stat.name, ShareCardTextStyle(16, 20, weight: 610), .color(theme.well.accent), x: 524, y: y + 14, width: 150)
            pen.text(stat.value, ShareCardTextStyle(29, 35, weight: 780, tracking: -0.025), .color(theme.well.accent),
                     x: 524, y: y + 6, width: 278, align: .trailing, glow: theme.statGlow)
        }
        for (index, stat) in card.supportStats.enumerated() {
            let y = 255 + CGFloat(index) * 29
            pen.box(CGRect(x: 524, y: y, width: 278, height: 1), theme.rule)
            pen.text(stat.name, ShareCardTextStyle(16, 20, weight: 610), .color(theme.well.legend), x: 524, y: y + 5, width: 150)
            pen.text(stat.value, ShareCardTextStyle(18, 22, weight: 780, tracking: -0.025), .color(theme.well.figure),
                     x: 524, y: y + 3, width: 278, align: .trailing)
        }
        guard let target = card.target else { return }
        pen.box(CGRect(x: 520, y: 433, width: 286, height: 29), radius: theme.radius(7), theme.targetPlate)
        pen.text(target + (card.isTargetMet ? "    ✓" : ""), ShareCardTextStyle(15, 18, weight: 670), .color(theme.phosphor),
                 x: 520, y: 438, width: 286, align: .center)
    }

    private func statGrid(_ pen: ShareCardPen, _ screen: CGRect) {
        if let target = card.target {
            pen.text(target + (card.isTargetMet ? "   ✓" : ""), ShareCardTextStyle(15, 18, weight: 650),
                     .color(theme.isPrint ? Color(rgba: ShareCardTheme.lime) : theme.phosphor),
                     x: 208, y: screen.minY + (theme.isPrint ? 10 : 14), width: 262, align: .trailing)
        }
        for (index, stat) in (card.leadStats + card.supportStats).enumerated() {
            let leads = index < AgentShareCard.leadCount
            let x = 40 + CGFloat(index % 3) * 149, y = 782 + CGFloat(index / 3) * 62
            pen.text(stat.name, ShareCardTextStyle(15, 18, weight: 610), .color(leads ? theme.well.accent : theme.well.legend),
                     x: x, y: y, width: 145)
            pen.text(stat.value, leads ? ShareCardTextStyle(28, 34, weight: 780, tracking: -0.025)
                         : ShareCardTextStyle(22, 27, weight: 780, tracking: -0.025),
                     .color(leads ? theme.well.accent : theme.well.figure), x: x, y: y + 19, width: 128,
                     glow: leads ? theme.statGlow : nil)
        }
    }

    // MARK: Equipment

    private func equipment(_ pen: ShareCardPen) {
        let slab = isWide ? CGRect(x: 506, y: 490, width: 314, height: 262) : CGRect(x: 506, y: 739, width: 336, height: 236)
        pen.box(slab, radius: theme.radius(20), theme.slab)
        let title = slab.minY + (theme.isPrint ? 9 : 14)
        if theme.isPrint { pen.box(CGRect(x: slab.minX, y: slab.minY, width: slab.width, height: 35), ShareCardTheme.black) }
        pen.text("W-ENGINE", ShareCardTextStyle(14, 17, weight: 730, tracking: 0.12),
                 .color(theme.isPrint ? PublicColor.white : theme.panel.legend), x: slab.minX + 16, y: title, width: 131)
        if card.engine?.isSignature == true {
            pen.text("SIGNATURE", ShareCardTextStyle(14, 17, weight: 740, tracking: 0.09),
                     theme.isPrint ? .hex(ShareCardTheme.lime) : .color(theme.panel.accent),
                     x: slab.maxX - 167, y: title, width: 151, align: .trailing)
        }
        let well = CGRect(x: 518, y: slab.minY + 40, width: slab.width - 24, height: isWide ? 92 : 80)
        pen.box(well, radius: theme.radius(13), theme.recess)
        if let engine = card.engine {
            let hasArt = pen.picture(engine.art, in: CGRect(x: 522, y: well.minY + (isWide ? 8 : 3), width: 75, height: 75))
            let x: CGFloat = hasArt ? 600 : 534
            pen.text(engine.name, isWide ? ShareCardTextStyle(19, 23, weight: 730, tracking: -0.02)
                         : ShareCardTextStyle(21, 26, weight: 730, tracking: -0.02),
                     .color(theme.well.figure), x: x, y: well.minY + (isWide ? 21 : 16), width: well.maxX - x - 1)
            pen.text(engine.detail, ShareCardTextStyle(16, 20, weight: 590), .color(theme.well.legend),
                     x: x, y: well.minY + (isWide ? 50 : 44), width: well.maxX - x - 4)
        } else {
            vacancy(pen, "No W-Engine equipped", in: well)
        }
        let first = slab.minY + (isWide ? 156 : 130)
        for index in 0..<2 {
            let row = CGRect(x: 518, y: first + CGFloat(index) * 49, width: well.width, height: 44)
            pen.box(row, radius: theme.radius(10), theme.recess)
            guard card.sets.indices.contains(index) else {
                vacancy(pen, index == 0 ? "No set bonus" : "No second set", in: row)
                continue
            }
            let set = card.sets[index]
            let hasArt = pen.picture(set.art, in: CGRect(x: 524, y: row.minY + 2, width: 40, height: 40))
            let x: CGFloat = hasArt ? 570 : 534
            pen.text(set.name, ShareCardTextStyle(17, 21, weight: 650), .color(theme.well.figure),
                     x: x, y: row.minY + 11, width: row.maxX - 78 - x)
            pen.text("\(set.pieces) pc", ShareCardTextStyle(18, 22, weight: 790), .color(theme.well.accent),
                     x: row.maxX - 80, y: row.minY + 10, width: 65, align: .trailing)
        }
    }

    private func vacancy(_ pen: ShareCardPen, _ note: String, in rect: CGRect) {
        pen.text(note, ShareCardTextStyle(15, 18, weight: 590), .color(theme.well.legend.opacity(0.7)),
                 x: rect.minX, y: rect.midY - 9, width: rect.width, align: .center)
    }

    // MARK: Discs

    private func discs(_ pen: ShareCardPen) {
        if !isWide {
            let style = ShareCardTextStyle(15, 18, weight: 750, tracking: 0.12)
            pen.text("DRIVE DISCS", style, .color(theme.panel.legend), x: 25, y: 986, width: 155)
            pen.text("0\(card.discCount)   /   06", ShareCardTextStyle(15, 18, weight: 750, tracking: 0.08),
                     .color(theme.panel.legend), x: 664, y: 986, width: 175, align: .trailing)
            pen.ruler(CGRect(x: 171, y: 992, width: 480, height: 9), theme.rulerInk)
        }
        for (index, disc) in card.discs.enumerated() {
            let cell = isWide
                ? CGRect(x: 836 + CGFloat(index % 2) * 297, y: 64 + CGFloat(index / 2) * 233, width: 285, height: 222)
                : CGRect(x: 22 + CGFloat(index % 3) * 277, y: 1016 + CGFloat(index / 3) * 244, width: 266, height: 232)
            guard pen.reaches(cell, by: 16) else { continue }
            discCell(pen, disc, slot: index + 1, in: cell)
        }
    }

    private func discCell(_ pen: ShareCardPen, _ disc: AgentShareCard.Disc?, slot: Int, in cell: CGRect) {
        let showsRolls = card.isGraded && privacy.showsSlotBreakdown
        let x = cell.minX, y = cell.minY
        /// Right-hand columns keep their distance from the cell's right edge.
        let right = cell.maxX - 285
        pen.box(cell, radius: theme.radius(18), theme.discSlab)
        if theme.isPrint {
            pen.box(CGRect(x: x, y: y, width: cell.width, height: 32),
                    disc?.isSecondSet == true ? ShareCardTheme.cobalt : ShareCardTheme.black)
            pen.box(CGRect(x: x, y: y + 32, width: 6, height: 72),
                    disc?.isSecondSet == true ? ShareCardTheme.cobalt : ShareCardTheme.vermilion)
        }
        let title = theme.isPrint ? ShareCardInk.color(PublicColor.white) : .color(theme.panel.legend)
        let marks = theme.isPrint ? ShareCardInk.hex(ShareCardTheme.lime) : nil
        pen.text("[\(slot)]", ShareCardTextStyle(15, 18, weight: 820), marks ?? .color(theme.panel.figure), x: x + 12, y: y + 10, width: 34)
        let ledger = CGRect(x: x + 9, y: y + 105, width: cell.width - 18, height: isWide ? 108 : 118)
        let well = CGRect(x: x + 10, y: y + 35, width: 63, height: 63)
        pen.box(well, radius: theme.radius(31.5), theme.recess)
        pen.box(ledger, radius: theme.radius(11), theme.ledger)
        guard let disc else {
            pen.text("Empty slot", ShareCardTextStyle(15, 18, weight: 640), title, x: x + 40, y: y + 10, width: 173)
            pen.text("No disc worn", ShareCardTextStyle(15, 18, weight: 590), .color(theme.well.legend.opacity(0.7)),
                     x: ledger.minX, y: ledger.midY - 9, width: ledger.width, align: .center)
            return
        }
        pen.text(disc.setName, ShareCardTextStyle(15, 18, weight: 640), title, x: x + 40, y: y + 10, width: cell.width - 112)
        pen.text(disc.level, ShareCardTextStyle(15, 18, weight: 750), marks ?? .color(theme.panel.accent),
                 x: right + 211, y: y + 10, width: 61, align: .trailing)
        // A hair larger than its well, so the disc's own rim falls outside it.
        if !pen.clipped(to: well, radius: theme.radius(31.5)).picture(disc.art, in: well.insetBy(dx: -2, dy: -2)) {
            pen.text(String(disc.setName.prefix(1)), ShareCardTextStyle(26, 31, weight: 800), .color(theme.well.legend),
                     x: well.minX, y: well.minY + 16, width: well.width, align: .center)
        }
        if showsRolls, let grade = disc.grade {
            if theme.isPrint { pen.box(CGRect(x: right + 198, y: y + 39, width: 78, height: 34), ShareCardTheme.lime) }
            pen.text(disc.main.name, ShareCardTextStyle(15, 18, weight: 660), .color(theme.panel.legend), x: x + 82, y: y + 41, width: 106)
            pen.text(disc.main.value, ShareCardTextStyle(27, 33, weight: 810, tracking: -0.03), .color(theme.panel.figure),
                     x: x + 81, y: y + 60, width: 108)
            let tier = grade.tier.rawValue
            pen.text(tier, tier.count > 3 ? ShareCardTextStyle(24, 29, weight: 950, tracking: -0.05)
                         : ShareCardTextStyle(25, 31, weight: 950, tracking: -0.05),
                     theme.discTierInk(grade.tier), x: right + 192, y: y + 41, width: 80, align: .trailing)
            pen.text(grade.rolls, ShareCardTextStyle(14, 17, weight: 670), .color(theme.panel.legend),
                     x: right + 184, y: y + 72, width: 88, align: .trailing)
        } else {
            // Portrait cells are 19 points narrower, so their one-line heading is set a size down.
            let value = ShareCardTextStyle(isWide ? 29 : 27, isWide ? 35 : 33, weight: 810, tracking: -0.03)
            let valueWidth = min(104, value.width(of: disc.main.value)), nameLeft = x + (isWide ? 87 : 82)
            pen.text(disc.main.name, isWide ? ShareCardTextStyle(17, 21, weight: 660) : ShareCardTextStyle(15, 18, weight: 660),
                     .color(theme.panel.legend), x: nameLeft, y: y + (isWide ? 55 : 57), width: right + 269 - valueWidth - 6 - nameLeft)
            pen.text(disc.main.value, value, .color(theme.panel.figure), x: right + 165, y: y + (isWide ? 48 : 49), width: 104,
                     align: .trailing)
        }
        for (index, line) in disc.lines.prefix(4).enumerated() {
            substat(pen, line, showsRolls: showsRolls, x: x, right: right, y: y + 111 + CGFloat(index) * (isWide ? 23 : 26))
        }
    }

    private func substat(_ pen: ShareCardPen, _ line: AgentShareCard.Line, showsRolls: Bool, x: CGFloat, right: CGFloat, y: CGFloat) {
        pen.text(line.name, ShareCardTextStyle(16, 20, weight: 560), .color(line.isUseful ? theme.well.accent : theme.well.legend),
                 x: x + 20, y: y + 1, width: showsRolls ? 107 + right - x : 140)
        pen.text(line.value, ShareCardTextStyle(17, 21, weight: 690), .color(line.isUseful ? theme.well.accent : theme.well.figure),
                 x: right + 175, y: y, width: 89, align: .trailing)
        guard showsRolls, let upgrades = line.upgrades, upgrades > 0 else { return }
        let chip = CGRect(x: right + 133, y: y + 1, width: 33, height: 19)
        pen.box(chip, radius: theme.radius(6), line.isUseful ? theme.chipLit : theme.chipDim)
        pen.text("+\(upgrades)", ShareCardTextStyle(14, 17, weight: 750),
                 line.isUseful ? .hex(ShareCardTheme.black) : .color(theme.chipDimInk),
                 x: chip.minX, y: chip.minY + 1, width: chip.width, align: .center)
    }
}

extension ShareCardPen {
    /// A recessed row of lamps, the first `lit` of them on.
    nonisolated func cells(_ rect: CGRect, count: Int, lit: Int, _ light: ShareCardMaterial, _ theme: ShareCardTheme) {
        box(rect, radius: theme.radius(7), theme.cellWell)
        let inner = rect.insetBy(dx: 5, dy: 5)
        let width = (inner.width - 4 * CGFloat(count - 1)) / CGFloat(count)
        for index in 0..<count {
            box(CGRect(x: inner.minX + CGFloat(index) * (width + 4), y: inner.minY, width: width, height: inner.height),
                radius: theme.radius(2), index < lit ? light : ShareCardTheme.cellOff)
        }
    }
}
