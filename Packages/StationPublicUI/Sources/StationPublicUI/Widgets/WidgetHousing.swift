import StationCore
import StationDesignKit
import SwiftUI

struct WidgetBackdrop: View {
    let image: CGImage
    let preset: StationPreset
    let large: Bool

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = large ? 165 : geo.size.height
            let fit = max(width / CGFloat(image.width), height / CGFloat(image.height)) * preset.zoom
            let box = CGSize(width: CGFloat(image.width) * fit, height: CGFloat(image.height) * fit)
            let dx = max(0, (box.width - width) / 2)
            let dy = max(0, (box.height - height) / 2)
            let black = PublicColor.black
            Image(decorative: image, scale: 1).resizable()
                .frame(width: box.width, height: box.height)
                .offset(x: min(dx, max(-dx, width * preset.x)), y: min(dy, max(-dy, height * preset.y)))
                .frame(width: width, height: height)
                .overlay {
                    LinearGradient(colors: [black.opacity(0.92), black.opacity(0.79), .clear,
                                             black.opacity(large ? 0 : 0.79), black.opacity(large ? 0.16 : 0.94)],
                                   startPoint: .leading, endPoint: .trailing)
                    if preset.darkEdges { Color.clear.background(black.opacity(0.24)) }
                    LinearGradient(colors: [.clear, large ? PublicColor.recess : black.opacity(0.65)],
                                   startPoint: .center, endPoint: .bottom)
                }.clipped()
        }
    }
}

struct WidgetHousing<Art: View>: View {
    let frame: StationPreset.Frame
    let graphite: Bool
    @ViewBuilder var art: Art

    private var finish: [Color] {
        switch frame {
        case .stock, .randomPlay: [PublicColor.bezel, PublicColor.recess, PublicColor.sidebarChamber]
        case .bleed: [PublicColor.ground]
        case .chamfer:
            graphite ? [PublicColor.dimMetal, PublicColor.bezel, PublicColor.inactiveMetal, PublicColor.recess]
                : [PublicColor.verifyDetail, PublicColor.white, PublicColor.aluminum, PublicColor.verifyDetail, PublicColor.white]
        case .smoked: [PublicColor.aluminum, PublicColor.faint, PublicColor.dimMetal, PublicColor.aluminum]
        case .contactPrint: [PublicColor.contact, PublicColor.verifyDetail, PublicColor.contact]
        }
    }

    var body: some View {
        let inset: CGFloat = switch frame {
        case .stock, .chamfer, .randomPlay: 10
        case .bleed: 0
        case .contactPrint, .smoked: 7
        }
        ZStack {
            LinearGradient(colors: finish, startPoint: .topLeading, endPoint: .bottomTrailing)
            ZStack {
                LinearGradient(colors: [PublicColor.lcdGlass, PublicColor.sidebarChamber],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                art
                if frame == .smoked {
                    LinearGradient(colors: [PublicColor.white.opacity(0.19), .clear, PublicColor.white.opacity(0.08)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
            .clipShape(WidgetOpening(chamfer: frame == .chamfer))
            .overlay { WidgetOpening(chamfer: frame == .chamfer).stroke(PublicColor.black.opacity(0.85), lineWidth: 2) }
            .padding(inset)
            if frame == .randomPlay {
                Text("RANDOM PLAY / 06").dial(8, .bold).tracking(1).padding(3).background(PublicColor.recess)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
            if frame == .contactPrint {
                Path { path in
                    path.addLines([CGPoint(x: 0, y: 36), CGPoint(x: 36, y: 0), CGPoint(x: 36, y: 36)])
                }.fill(PublicColor.aluminum).frame(width: 36, height: 36)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(7)
            }
            if frame.paid {
                Rectangle().fill(frame == .contactPrint || frame == .smoked ? PublicColor.down : PublicColor.lcdGlass)
                    .frame(width: 38, height: 3).padding(.top, 2).padding(.horizontal, 26)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: frame == .contactPrint ? .topLeading : .topTrailing)
            }
        }
    }
}

nonisolated private struct WidgetOpening: Shape {
    let chamfer: Bool

    func path(in rect: CGRect) -> Path {
        if !chamfer { return Path(roundedRect: rect, cornerRadius: 16) }
        let x = rect.width, y = rect.height
        var path = Path()
        path.addLines([CGPoint(x: 0, y: 24), CGPoint(x: 24, y: 0), CGPoint(x: x - 14, y: 0)])
        path.addQuadCurve(to: CGPoint(x: x, y: 14), control: CGPoint(x: x, y: 0))
        path.addLine(to: CGPoint(x: x, y: y - 24))
        path.addLine(to: CGPoint(x: x - 24, y: y))
        path.addLine(to: CGPoint(x: 14, y: y))
        path.addQuadCurve(to: CGPoint(x: 0, y: y - 14), control: CGPoint(x: 0, y: y))
        path.closeSubpath()
        return path
    }
}
