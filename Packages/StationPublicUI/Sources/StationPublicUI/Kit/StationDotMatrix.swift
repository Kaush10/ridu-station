import StationDesignKit
import SwiftUI

/// A line of 5 × 7 dot-matrix glyphs: the hardware numerals on the Endgame clock, the Events cooldown LCD, the Pulls
/// oscilloscope and the pity dials. The view is as wide as its glyphs and as tall as one row of them.
struct StationDotMatrix: View, Equatable {
    struct Metrics: Hashable {
        /// The side of one dot.
        let dot: CGFloat
        /// The distance from one dot to the next, across and down.
        let step: CGFloat
        /// The space between two glyphs.
        let gap: CGFloat
        let corner: CGFloat

        var height: CGFloat { step * 6 + dot }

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
        let width = characters.map(metrics.advance).reduce(0, +) + metrics.gap * CGFloat(max(0, characters.count - 1))
        Canvas { context, _ in
            let path = Self.path(characters, metrics: metrics, diamondZero: diamondZero)
            var lit = context
            if let glow { lit.addFilter(.shadow(color: glow, radius: glowRadius)) }
            lit.fill(path, with: .color(ink))
        }
        .frame(width: max(1, width), height: metrics.height)
        .accessibilityHidden(true)
    }

    private static func path(_ characters: [Character], metrics: Metrics, diamondZero: Bool) -> Path {
        var path = Path()
        var cursor: CGFloat = 0
        func dot(_ rect: CGRect, corner: CGFloat) {
            path.addRoundedRect(in: rect, cornerSize: CGSize(width: corner, height: corner))
        }
        for (index, character) in characters.enumerated() {
            if index > 0 { cursor += metrics.gap }
            switch character {
            case ":":
                let x = cursor + (metrics.step * 2 - metrics.dot) / 2
                for row in [1.6, 4.6] {
                    dot(CGRect(x: x, y: row * metrics.step, width: metrics.dot, height: metrics.dot),
                        corner: metrics.corner)
                }
            case ".":
                let side = metrics.dot * 1.35
                dot(CGRect(x: cursor + (metrics.step * 1.4 - side) / 2, y: metrics.height - side, width: side,
                           height: side), corner: metrics.corner * 1.35)
            default:
                let rows = character == "0" && diamondZero ? Self.diamond : glyphs[character] ?? []
                for (row, bits) in rows.enumerated() {
                    for column in 0..<5 where bits & (1 << (4 - column)) != 0 {
                        dot(CGRect(x: cursor + CGFloat(column) * metrics.step, y: CGFloat(row) * metrics.step,
                                   width: metrics.dot, height: metrics.dot), corner: metrics.corner)
                    }
                }
            }
            cursor += metrics.advance(character)
        }
        return path
    }
}
