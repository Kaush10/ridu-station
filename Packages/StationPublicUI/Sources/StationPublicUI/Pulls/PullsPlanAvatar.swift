import StationCore
import StationDesignKit
import SwiftUI

/// The plan's face in a machined bezel: an anodized outer ring, a dark collar, and a recessed CRT screen with a top
/// specular and scanlines over the agent, the Ridu Stroll chibi, or an empty +.
struct PullsPlanAvatar: View {
    let avatar: PullsBoard.Avatar
    let size: CGFloat

    var body: some View {
        let collar = size * 68 / 78, screen = size * 60 / 78
        ZStack {
            PublicSurface(shape: .rounded(999), paints: [.solid(PullsStyle.bezelDark)],
                          shadows: [.outer(0, 0, 0, 1, 0x000000FF), .outer(0, 8, 16, -6, 0x000000B3)])
            Circle().fill(AngularGradient(stops: [.init(color: PullsStyle.bezelLight, location: 0),
                                                  .init(color: PullsStyle.bezelDark, location: 0.2),
                                                  .init(color: PullsStyle.bezelMid, location: 0.4),
                                                  .init(color: PullsStyle.bezelDeep, location: 0.6),
                                                  .init(color: PullsStyle.bezelPale, location: 0.8),
                                                  .init(color: PullsStyle.bezelLight, location: 1)],
                                          center: .center, angle: .degrees(120)))
            PublicSurface(shape: .rounded(999), paints: [],
                          shadows: [.inset(0, 1, 0, 0, 0xFFFFFF3D), .inset(0, -1, 0, 0, 0x00000099)])
            PublicSurface(shape: .rounded(999), paints: [.linear(angle: 180, stops: [
                .init(color: PullsStyle.collarTop, location: 0), .init(color: PullsStyle.collarBottom, location: 1),
            ])], shadows: [.inset(0, 1, 2, 0, 0x000000CC), .inset(0, -1, 0, 0, 0xFFFFFF1A)])
                .frame(width: collar, height: collar)
            ZStack {
                RadialGradient(stops: [.init(color: PullsStyle.screenGlow, location: 0),
                                       .init(color: PullsStyle.screenMid, location: 0.55),
                                       .init(color: PullsStyle.screenEdge, location: 1)],
                               center: UnitPoint(x: 0.5, y: 0.42), startRadius: 0, endRadius: screen * 0.71)
                if avatar.kind == .none {
                    Image(systemName: "plus")
                        .fixedPublicFont(.symbol(screen * 0.36, .medium))
                        .foregroundStyle(PublicColor.text)
                } else {
                    PublicRemoteImage(avatar.art, focus: .top, fit: isChibi) {
                        Image(systemName: "person.crop.circle.fill")
                            .fixedPublicFont(.symbol(screen * 0.38, .medium))
                            .foregroundStyle(PublicColor.muted)
                    }
                    .frame(width: screen * 74 / 60, height: screen * 74 / 60)
                    .offset(y: screen * 2 / 60)
                }
                PublicSurface(shape: .rounded(999),
                              paints: [.stripes(angle: 180, color: Color(rgba: 0x0000002E), from: 0, to: 1, period: 3),
                                       .linear(angle: 155, stops: [.init(color: PublicColor.white.opacity(0.2), location: 0),
                                                                   .init(color: PublicColor.white.opacity(0), location: 0.4)])],
                              shadows: [.inset(0, 0, 12, 0, 0x000000A6), .inset(0, 0, 0, 1, 0xFFFFFF14),
                                        .inset(0, 2, 6, 0, 0x000000F2)])
            }
            .frame(width: screen, height: screen)
            .clipShape(.circle)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(avatar.title)
    }

    private var isChibi: Bool {
        if case .riduStroll = avatar.kind { return true }
        return false
    }
}
