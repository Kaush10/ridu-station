import StationCore
import StationDesignKit
import SwiftUI

struct AgentsPortrait: View {
    let name: String
    let art: URL?
    var attribute: Attribute?
    var radius: CGFloat = PublicRadius.tile
    var depth: CRTDepth = .tile
    var focus = UnitPoint(x: 0.5, y: 0.3)
    var monogram: CGFloat = 26
    /// Pre-fetched art for offscreen share rendering where async image loading would stay empty.
    var image: Image?
    var imageSize: CGSize?
    /// A7 framing for an agent portrait. Without it the art keeps the `focus` crop.
    var framing: AgentArtFraming?

    var body: some View {
        let tint = Attribute.tint(attribute)
        ZStack {
            LinearGradient(colors: [tint.opacity(0.34), PublicColor.artGround], startPoint: .top, endPoint: .bottom)
            if let framing, art != nil, image == nil {
                PublicFramedImage(art, framing: framing.cacheName, live: framing.isMorphing) {
                    framing.place(image: $0, frame: $1)
                } placeholder: {
                    initials(tint)
                }
            } else {
                initials(tint)
            }
            if let image {
                GeometryReader { box in
                    if let framing, let imageSize, let rect = framing.place(image: imageSize, frame: box.size) {
                        image.resizable()
                            .frame(width: rect.width, height: rect.height)
                            .position(x: rect.midX, y: rect.midY)
                    } else {
                        image.resizable().scaledToFill()
                            .frame(width: box.size.width, height: box.size.height,
                                   alignment: Alignment(horizontal: focus.x < 0.34 ? .leading : focus.x > 0.66 ? .trailing : .center,
                                                        vertical: focus.y < 0.34 ? .top : focus.y > 0.66 ? .bottom : .center))
                    }
                }
            } else if art != nil, framing == nil {
                PublicRemoteImage(art, focus: focus)
            }
        }
        .clipShape(.rect(cornerRadius: radius))
        .crtGlass(radius: radius, depth: depth, cached: !(framing?.isMorphing ?? false))
        .background(PublicColor.artGround, in: .rect(cornerRadius: radius))
        .accessibilityHidden(true)
    }

    private func initials(_ tint: Color) -> some View {
        Text(Self.monogram(name))
            .publicText(AgentsStyle.monogram(monogram),
                        color: tint.mix(with: .white, by: 0.35).opacity(monogram > 60 ? 0.35 : 0.7))
            .minimumScaleFactor(0.4)
            .padding(6)
    }

    static func monogram(_ name: String) -> String {
        let words = name.split(separator: " ").filter { $0.first?.isLetter ?? false }
        guard words.count > 1 else { return String(name.prefix(2)) }
        return words.prefix(2).compactMap(\.first).map(String.init).joined()
    }
}

struct AgentsDiscGlyph: View {
    let set: String
    var size: CGFloat = 38

    var body: some View {
        let hue = Double(set.unicodeScalars.reduce(0) { ($0 * 31 + Int($1.value)) % 997 }) / 997
        let tint = AgentsStyle.discTint(hue)
        ZStack {
            Circle().fill(RadialGradient(colors: [tint.opacity(0.5), PublicColor.recess], center: .center,
                                         startRadius: 0, endRadius: size / 2))
            Circle().strokeBorder(tint.opacity(0.75), lineWidth: 1.5).padding(size * 0.14)
            Circle().strokeBorder(tint.opacity(0.35), lineWidth: 1).padding(size * 0.28)
            Circle().fill(PublicColor.ground).frame(width: size * 0.2, height: size * 0.2)
        }
        .frame(width: size, height: size)
        .overlay { Circle().strokeBorder(PublicColor.black, lineWidth: 1) }
        .accessibilityHidden(true)
    }
}
