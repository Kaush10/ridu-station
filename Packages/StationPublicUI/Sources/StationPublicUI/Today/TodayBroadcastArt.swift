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
            split(count: 2) { index in
                challenge(scores, assault: index == 1)
            }
        case .banners(let signals):
            split(count: signals.count) { index in
                signal(signals[index], count: signals.count)
            }
        }
    }

    private func split(count: Int, @ViewBuilder panel: @escaping (Int) -> some View) -> some View {
        GeometryReader { box in
            let width = box.size.width / CGFloat(count)
            let cut = count == 1 ? 0 : min(width * 0.3, box.size.height * 0.23)
            ZStack(alignment: .topLeading) {
                PublicColor.ground
                ForEach(0..<count, id: \.self) { index in
                    panel(index)
                        .frame(width: width + cut, height: box.size.height)
                        .clipShape(PanelCut(cut: cut, gap: preview ? 1 : 3, first: index == 0, last: index == count - 1))
                        .offset(x: CGFloat(index) * width - cut / 2)
                }
            }
            .overlay(alignment: .topLeading) {
                if !preview {
                    HStack(spacing: 6) {
                        Image(systemName: channel.id == .endgame ? "scope" : "waveform")
                            .fixedPublicFont(.symbol(13, .black))
                        Text(channel.kicker.uppercased())
                            .fixedPublicFont(.text(12, .black, expanded: true))
                            .italic()
                    }
                    .foregroundStyle(PublicColor.passYellow)
                    .padding(.leading, 32)
                    .padding(.trailing, 24)
                    .padding(.top, 12)
                    .padding(.bottom, 7)
                    .background(PublicColor.ground, in: PanelCut(cut: 12, gap: 0, first: true, last: false))
                }
            }
        }
    }

    private func challenge(_ scores: TodayBroadcastChannel.Endgame, assault: Bool) -> some View {
        let tint = assault ? (scores.adversity ? PublicColor.spillCrimson : PublicColor.rankA) : PublicColor.amber
        let badge = assault ? (scores.adversity ? "f/ff/Badge_Deadly_Assault_Disintegration.png"
                                               : "d/dd/Badge_Deadly_Assault_Line_Breaker.png")
                            : "d/d2/Badge_Shiyu_Defense_Adaption.png"
        let url = URL(string: "https://static.wikia.nocookie.net/zenless-zone-zero/images/\(badge)/revision/latest")
        return PosterInk(tint: tint)
            .overlay {
                GeometryReader { box in
                    let edge = box.size.height * (preview ? 0.77 : 0.49)
                    PublicRemoteImage(scores.remoteArt ? url : nil, fit: true) {
                        Image(systemName: assault ? "bolt.shield.fill" : "shield.lefthalf.filled")
                            .fixedPublicFont(.symbol(edge * 0.68, .black))
                            .foregroundStyle(PublicColor.ground)
                    }
                    .frame(width: edge, height: edge)
                    .position(x: box.size.width * (assault ? 0.53 : 0.5), y: box.size.height * (preview ? 0.40 : 0.39))
                }
            }
            .overlay(alignment: .bottom) {
                if !preview {
                    VStack(spacing: 2) {
                        nameplate(assault ? "Deadly Assault" : "Shiyu Defense", size: 14, tint: tint)
                            .padding(.bottom, 4)
                        Text(assault ? (scores.adversity ? "ADVERSITY" : "HIGHEST STARS") : scores.shiyuLabel.uppercased())
                            .fixedPublicFont(.text(10, .heavy, expanded: true))
                            .tracking(0.8)
                            .foregroundStyle(tint)
                        HStack(spacing: 4) {
                            if assault {
                                Image(systemName: "star.fill")
                                    .fixedPublicFont(.symbol(20, .black))
                                    .foregroundStyle(PublicColor.passYellow)
                            }
                            Text(assault ? "\(scores.stars.map(String.init) ?? "—")/\(scores.limit)" : scores.shiyuValue)
                                .fixedPublicFont(.text(32, .black, expanded: true, tabular: true, italic: true))
                                .foregroundStyle(PublicColor.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                        }
                        .frame(height: 34)
                    }
                    .padding(.horizontal, 42)
                    .padding(.bottom, 10)
                    .offset(x: assault ? -6 : -8)
                }
            }
    }

    private func signal(_ signal: TodayBroadcastChannel.Signal, count: Int) -> some View {
        PosterInk(tint: signal.tint)
            .overlay {
                if let face = signal.face, let framing = AgentArtFraming(face, role: preview ? .avatar : .hero) {
                    PublicFramedImage(signal.art, framing: framing.cacheName, place: framing.place) {
                        initial(signal.name)
                    }
                    .offset(y: preview ? -9 : 0)
                } else {
                    PublicRemoteImage(signal.art, fit: true) { initial(signal.name) }
                        .padding(.bottom, preview ? 14 : 40)
                }
            }
            .overlay(alignment: .bottom) {
                if !preview {
                    LinearGradient(colors: [.clear, PublicColor.black.opacity(0.9)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 74)
                        .overlay(alignment: .bottom) {
                            VStack(spacing: 0) {
                                Text("S RANK")
                                    .fixedPublicFont(.text(10, .black, expanded: true))
                                    .tracking(1.5)
                                    .foregroundStyle(PublicColor.passYellow)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 2)
                                    .background(PublicColor.ground, in: PanelCut(cut: 4, gap: 0, first: false, last: false))
                                nameplate(signal.name, size: count > 2 ? 16 : 23, tint: PublicColor.white)
                            }
                            .padding(.horizontal, count == 1 ? 12 : count == 2 ? 41 : 26)
                            .padding(.bottom, 15)
                            .offset(x: count > 1 ? -7 : 0)
                        }
                }
            }
    }

    private func initial(_ name: String) -> some View {
        Text(name.prefix(1).uppercased())
            .fixedPublicFont(.text(preview ? 35 : 100, .black, expanded: true))
            .italic()
            .foregroundStyle(PublicColor.ground)
    }

    private func nameplate(_ text: String, size: CGFloat, tint: Color) -> some View {
        Text(text.uppercased())
            .fixedPublicFont(.text(size, .black, expanded: text.count <= 9, italic: true))
            .tracking(-0.45)
            .lineLimit(1)
            .minimumScaleFactor(0.45)
            .foregroundStyle(PublicColor.ground)
            .frame(height: size * 1.15)
            .padding(.horizontal, 10)
            .padding(.vertical, 2)
            .background(tint, in: PanelCut(cut: 6, gap: 0, first: false, last: false))
            .rotationEffect(.degrees(-4))
    }
}

private nonisolated struct PanelCut: Shape {
    let cut: CGFloat
    let gap: CGFloat
    let first: Bool
    let last: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addLines([
            CGPoint(x: first ? 0 : cut + gap, y: 0),
            CGPoint(x: last ? rect.width : rect.width - gap, y: 0),
            CGPoint(x: last ? rect.width : rect.width - cut - gap, y: rect.height),
            CGPoint(x: first ? 0 : gap, y: rect.height),
        ])
        path.closeSubpath()
        return path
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
