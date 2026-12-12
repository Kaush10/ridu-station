import StationDesignKit
import SwiftUI

/// A line of 5 × 7 dot-matrix glyphs: the hardware numerals on the Endgame clock, the Events cooldown LCD, the Pulls
/// oscilloscope and the pity dials. The view is as wide as its glyphs and `height` tall, with the glyphs centred on
/// seven steps. A glowing line bleeds sideways past its frame so neither end of the glow is cut off.
struct StationDotMatrix: View, Equatable {
    struct Metrics: Hashable {
        /// The side of one dot.
        let dot: CGFloat
        /// The distance from one dot to the next, across and down.
        let step: CGFloat
        /// The space between two glyphs.
        let gap: CGFloat
        let corner: CGFloat
        /// The decimal point's corner; nil draws it round.
        var pointCorner: CGFloat?

        func advance(_ character: Character) -> CGFloat {
            switch character {
            case ":": step * 2
            case " ", ".": step * 1.4
            default: step * 5
            }
        }
    }

    let text: String
    let metrics: Metrics
    /// The frame's height; nil fits seven steps.
    var height: CGFloat?
    /// The narrowest the frame gets; a shorter line is centred in it.
    var minWidth: CGFloat = 0
    var ink = PublicColor.lcdInk
    var glow: Color?
    var glowRadius: CGFloat = 4
    /// Pulls draws its zero as a diamond; the clocks keep the slashed zero that tells 0 from O.
    var diamondZero = false

    private static let diamond: [UInt8] = [0b00100, 0b01010, 0b10001, 0b10001, 0b10001, 0b01010, 0b00100]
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
        "D": [0b11100, 0b10010, 0b10001, 0b10001, 0b10001, 0b10010, 0b11100],
        "H": [0b10001, 0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b10001],
        "/": [0b00001, 0b00010, 0b00010, 0b00100, 0b01000, 0b01000, 0b10000],
    ]

    var body: some View {
        let characters = Array(text), metrics = metrics, ink = ink, glow = glow, glowRadius = glowRadius
        let diamondZero = diamondZero
        let width = characters.map(metrics.advance).reduce(0, +) + metrics.gap * CGFloat(max(0, characters.count - 1))
        let bleed = glow == nil ? 0 : glowRadius * 2, inset = max(0, minWidth - width) / 2
        Canvas { context, size in
            let origin = CGPoint(x: bleed + inset, y: (size.height - metrics.step * 7) / 2)
            let path = Self.path(characters, metrics: metrics, origin: origin, diamondZero: diamondZero)
            var lit = context
            if let glow { lit.addFilter(.shadow(color: glow, radius: glowRadius)) }
            lit.fill(path, with: .color(ink))
        }
        .frame(width: max(minWidth, width) + bleed * 2, height: height ?? metrics.step * 7)
        .padding(.horizontal, -bleed)
        .accessibilityHidden(true)
    }

    private static func path(_ characters: [Character], metrics: Metrics, origin: CGPoint, diamondZero: Bool) -> Path {
        var path = Path()
        var cursor = origin.x
        func dot(_ rect: CGRect, corner: CGFloat) {
            path.addRoundedRect(in: rect, cornerSize: CGSize(width: corner, height: corner))
        }
        for (index, character) in characters.enumerated() {
            if index > 0 { cursor += metrics.gap }
            switch character {
            case ":":
                let x = cursor + (metrics.step * 2 - metrics.dot) / 2
                for row in [1.6, 4.6] {
                    dot(CGRect(x: x, y: origin.y + row * metrics.step, width: metrics.dot, height: metrics.dot),
                        corner: metrics.corner)
                }
            case ".":
                let side = metrics.dot * 1.35
                let point = CGRect(x: cursor + (metrics.step * 1.4 - side) / 2, y: origin.y + metrics.step * 5.8,
                                   width: side, height: side)
                if let corner = metrics.pointCorner { dot(point, corner: corner) } else { path.addEllipse(in: point) }
            default:
                let rows = character == "0" && diamondZero ? Self.diamond : glyphs[character] ?? []
                for (row, bits) in rows.enumerated() {
                    for column in 0..<5 where bits & (1 << (4 - column)) != 0 {
                        dot(CGRect(x: cursor + CGFloat(column) * metrics.step, y: origin.y + CGFloat(row) * metrics.step,
                                   width: metrics.dot, height: metrics.dot), corner: metrics.corner)
                    }
                }
            }
            cursor += metrics.advance(character)
        }
        return path
    }
}
