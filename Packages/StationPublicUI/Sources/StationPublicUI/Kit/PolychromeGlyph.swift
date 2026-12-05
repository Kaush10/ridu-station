import StationDesignKit
import SwiftUI

struct PolychromeGlyph: View {
    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: side, y: side)
            context.rotate(by: .degrees(-8))
            Self.draw(in: &context)
        }
        .accessibilityHidden(true)
    }

    private static let mount = CGRect(x: -0.42, y: -0.31, width: 0.84, height: 0.62)
    private static let window = CGRect(x: -0.33, y: -0.165, width: 0.66, height: 0.33)
    private static let mountInk = Gradient(colors: [Color(hex: 0xF5F6F8), Color(hex: 0xC9CDD2), Color(hex: 0x8F949B)])
    private static let sprocketInk = Color(hex: 0x1B1D21)
    private static let inks = [Color(hex: 0x2FD3F5), Color(hex: 0xFF4FA0), Color(hex: 0xFFD338)]

    private static func draw(in context: inout GraphicsContext) {
        context.fill(Path(roundedRect: mount.insetBy(dx: -0.035, dy: -0.035), cornerRadius: 0.125),
                     with: .color(PublicColor.ground))
        context.fill(Path(roundedRect: mount, cornerRadius: 0.09),
                     with: .linearGradient(mountInk,
                                           startPoint: CGPoint(x: 0, y: mount.minY), endPoint: CGPoint(x: 0, y: mount.maxY)))
        for rail in [mount.minY + 0.073, mount.maxY - 0.073] {
            for hole in 0..<4 {
                let x = -0.27 + CGFloat(hole) * 0.18
                context.fill(Path(roundedRect: CGRect(x: x - 0.045, y: rail - 0.028, width: 0.09, height: 0.056), cornerRadius: 0.016),
                             with: .color(sprocketInk))
            }
        }

        let opening = Path(roundedRect: window, cornerRadius: 0.035)
        var film = context
        film.clip(to: opening)
        let lean: CGFloat = 0.14
        let edges = [window.minX - lean, -0.11, 0.11, window.maxX + lean]
        for (ink, color) in inks.enumerated() {
            var band = Path()
            band.move(to: CGPoint(x: edges[ink] + lean / 2, y: window.minY))
            band.addLine(to: CGPoint(x: edges[ink + 1] + lean / 2, y: window.minY))
            band.addLine(to: CGPoint(x: edges[ink + 1] - lean / 2, y: window.maxY))
            band.addLine(to: CGPoint(x: edges[ink] - lean / 2, y: window.maxY))
            band.closeSubpath()
            film.fill(band, with: .color(color))
        }
        var glint = Path()
        glint.move(to: CGPoint(x: window.minX, y: window.minY + 0.07))
        glint.addLine(to: CGPoint(x: window.minX + 0.2, y: window.minY))
        glint.addLine(to: CGPoint(x: window.minX + 0.29, y: window.minY))
        glint.addLine(to: CGPoint(x: window.minX, y: window.minY + 0.1))
        glint.closeSubpath()
        film.fill(glint, with: .color(.white.opacity(0.55)))
        context.stroke(opening, with: .color(PublicColor.ground.opacity(0.6)), lineWidth: 0.024)
    }
}
