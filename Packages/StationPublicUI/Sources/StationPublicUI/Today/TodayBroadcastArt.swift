import StationCore
import StationDesignKit
import SwiftUI

/// The rail uses the same inks as the large screen, with a tighter crop and no small print.
struct TodayBroadcastArt: View {
    let channel: TodayBroadcastChannel
    let preview: Bool

    var body: some View {
        switch channel.picture {
        case .version(let cover):
            PublicRemoteImage(cover) {
                PosterInk(tint: PublicColor.spillCobalt)
                    .overlay {
                        Text(channel.kicker.uppercased().replacingOccurrences(of: "VERSION ", with: "V"))
                            .fixedPublicFont(.text(preview ? 29 : 90, .black, expanded: true))
                            .italic()
                            .foregroundStyle(PublicColor.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.55)
                            .rotationEffect(.degrees(-8))
                            .offset(y: preview ? -6 : -12)
                    }
            }
            .overlay(alignment: .top) {
                if !preview {
                    LinearGradient(colors: [PublicColor.black.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 54)
                }
            }
            .overlay(alignment: .bottom) {
                if !preview {
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0),
                        .init(color: PublicColor.black.opacity(0.65), location: 0.55),
                        .init(color: PublicColor.black.opacity(0.92), location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                    .frame(height: 124)
                }
            }
        case .endgame(let scores):
            screen {
                if preview {
                    HStack(spacing: 2) {
                        challenge(scores, assault: false)
                        challenge(scores, assault: true)
                    }
                } else {
                    VStack(spacing: 6) {
                        challenge(scores, assault: false)
                        challenge(scores, assault: true)
                    }
                }
            }
        case .banners(let signals):
            screen {
                HStack(spacing: preview ? 2 : 6) {
                    ForEach(signals, id: \.name) { signal in
                        portrait(signal, count: signals.count)
                    }
                }
            }
        }
    }

    private func screen(@ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 0) {
            if !preview {
                Text(channel.kicker.uppercased())
                    .fixedPublicFont(.text(11, .bold, expanded: true))
                    .tracking(1.2)
                    .foregroundStyle(PublicColor.figureDim)
                    .padding(.leading, 29)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 38)
            }
            content()
                .padding([.horizontal, .bottom], preview ? 0 : 9)
        }
        .background(PublicColor.crtInk)
    }

    private func challenge(_ scores: TodayBroadcastChannel.Endgame, assault: Bool) -> some View {
        let tint = assault && !scores.adversity ? PublicColor.rankA : PublicColor.spillCrimson
        let badge = assault ? (scores.adversity ? "f/ff/Badge_Deadly_Assault_Disintegration.png"
                                               : "d/dd/Badge_Deadly_Assault_Line_Breaker.png")
                            : "d/d2/Badge_Shiyu_Defense_Adaption.png"
        let url = URL(string: "https://static.wikia.nocookie.net/zenless-zone-zero/images/\(badge)/revision/latest")
        let edge: CGFloat = preview ? 46 : 63
        return LinearGradient(colors: [tint.opacity(0.06), tint.opacity(0.11), tint.opacity(0.34)],
                              startPoint: .leading, endPoint: .trailing)
            .overlay(alignment: .trailing) {
                if !preview {
                    Text(assault ? "ASSAULT" : "SHIYU")
                        .fixedPublicFont(.text(74, .black))
                        .tracking(-4)
                        .fixedSize()
                        .scaleEffect(x: 0.76, y: 1.34, anchor: .trailing)
                        .foregroundStyle(PublicColor.black.opacity(0.36))
                        .padding(.trailing, 5)
                }
            }
            .overlay(alignment: preview ? .center : .trailing) {
                PublicRemoteImage(scores.remoteArt ? url : nil, fit: true) {
                    Image(systemName: assault ? "bolt.shield.fill" : "shield.lefthalf.filled")
                        .fixedPublicFont(.symbol(edge * 0.66, .black))
                        .foregroundStyle(LinearGradient.stationDisplay)
                }
                .frame(width: edge, height: edge)
                .padding(.trailing, preview ? 0 : 12)
                .offset(y: preview ? -7 : 0)
            }
            .overlay(alignment: .leading) {
                if !preview {
                    result(scores, assault: assault)
                        .padding(.leading, 13)
                        .padding(.trailing, 82)
                }
            }
            .modifier(ScreenPanel(preview: preview))
    }

    private func result(_ scores: TodayBroadcastChannel.Endgame, assault: Bool) -> some View {
        let title = assault ? (scores.adversity ? "Deadly Assault · Adversity" : "Deadly Assault") : "Shiyu Defense"
        return VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .fixedPublicFont(.text(15, .heavy, expanded: true))
                .foregroundStyle(PublicColor.figureDim)
                .lineLimit(1)
                .minimumScaleFactor(0.78)
            HStack(spacing: 9) {
                Text(assault ? scores.assaultScore ?? "—" : scores.shiyuValue)
                    .fixedPublicFont(.text(34, .black, tabular: true))
                    .tracking(-1)
                    .foregroundStyle(LinearGradient.stationDisplay)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .publicGlow(PublicColor.black.opacity(0.85), radius: 1, y: 2)
                if assault, let stars = scores.stars {
                    HStack(spacing: 4) {
                        Image(systemName: "star.fill")
                            .fixedPublicFont(.symbol(14, .heavy))
                            .foregroundStyle(LinearGradient.stationDisplayUrgent)
                        Text("\(stars)/\(scores.limit)")
                            .fixedPublicFont(.text(16, .black, tabular: true))
                            .foregroundStyle(LinearGradient.stationDisplay)
                    }
                    .fixedSize()
                } else if !assault, let rating = scores.shiyuBadge {
                    EndgameRatingGlyph(rating: rating, style: PublicTextStyle(21, .black, expanded: true, italic: true, maxScale: 1.1))
                }
            }
        }
    }

    private func portrait(_ signal: TodayBroadcastChannel.Signal, count: Int) -> some View {
        RadialGradient(colors: [signal.tint.opacity(0.34), signal.tint.opacity(0.10)],
                       center: UnitPoint(x: 0.5, y: 0.4), startRadius: 0, endRadius: preview ? 45 : 130)
            .overlay {
                if let framing = AgentArtFraming(signal.face, role: preview ? .avatar : .hero) {
                    PublicFramedImage(signal.art, framing: framing.cacheName, place: framing.place) {
                        initial(signal.name)
                    }
                    .offset(y: preview ? -7 : 0)
                } else {
                    PublicRemoteImage(signal.art, fit: true) { initial(signal.name) }
                        .padding(.bottom, preview ? 12 : 34)
                }
            }
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [.clear, PublicColor.crtInk.opacity(0.92), PublicColor.crtInk],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: preview ? 20 : 62)
            }
            .overlay(alignment: .bottom) {
                if !preview {
                    Text(signal.name)
                        .fixedPublicFont(.text(count > 2 ? 17 : 22, .black, expanded: true))
                        .foregroundStyle(LinearGradient.stationDisplay)
                        .lineLimit(2)
                        .minimumScaleFactor(0.62)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 6)
                        .padding(.bottom, 9)
                }
            }
            .modifier(ScreenPanel(preview: preview))
    }

    private func initial(_ name: String) -> some View {
        Text(name.prefix(1).uppercased())
            .fixedPublicFont(.text(preview ? 32 : 80, .black, expanded: true))
            .foregroundStyle(LinearGradient.stationDisplay)
            .opacity(0.6)
            .offset(y: preview ? 0 : -14)
    }
}

private struct ScreenPanel: ViewModifier {
    let preview: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: preview ? 2 : 6, style: .continuous)
        content.clipShape(shape)
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [PublicColor.white.opacity(0.16), PublicColor.white.opacity(0.04)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
    }
}

private struct PosterInk: View {
    let tint: Color

    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            let ink = PublicColor.ground
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(tint))
            var rays = Path()
            for index in 0..<18 {
                let angle = Double(index) * .pi / 9
                rays.move(to: CGPoint(x: w * 0.51, y: h * 0.4))
                for step in [angle, angle + 0.13] {
                    rays.addLine(to: CGPoint(x: w * (0.51 + cos(step)), y: h * (0.4 + sin(step))))
                }
                rays.closeSubpath()
            }
            context.fill(rays, with: .color(ink.opacity(0.16)))
            let step = max(3, h / 36)
            var dots = Path()
            for row in 0...Int(h / step) {
                let y = CGFloat(row) * step
                let d = step * (0.12 + 0.6 * abs(y / max(1, h) - 0.4))
                for x in stride(from: row.isMultiple(of: 2) ? 0 : step / 2, through: w, by: step) {
                    dots.addEllipse(in: CGRect(x: x, y: y, width: d, height: d))
                }
            }
            context.fill(dots, with: .color(ink.opacity(0.47)))
            var base = Path()
            base.addLines([CGPoint(x: 0, y: h * 0.72), CGPoint(x: w, y: h * 0.62),
                           CGPoint(x: w, y: h), CGPoint(x: 0, y: h)])
            context.stroke(base, with: .color(ink), lineWidth: h * 0.066)
            context.stroke(base, with: .color(tint), lineWidth: h * 0.038)
            context.fill(base, with: .color(ink))
        }
    }
}
