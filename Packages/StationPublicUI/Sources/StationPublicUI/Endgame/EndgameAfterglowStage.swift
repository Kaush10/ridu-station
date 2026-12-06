import StationCore
import StationDesignKit
import SwiftUI

struct EndgameAfterglowStarSocket: View {
    let isLit: Bool
    let isFresh: Bool
    let isLitKey: Bool
    let isPressed: Bool
    let reduceMotion: Bool
    let palette: EndgameStagePalette

    var body: some View {
        let side: CGFloat = isLitKey ? 52 : 44
        let iconSize: CGFloat = isLitKey ? 28 : 24
        Group {
            if isLitKey {
                ZStack {
                    PublicSurface(shape: .rounded(EndgameStyle.ceremonyLitStarRadius),
                                  paints: [.vertical([(0xFFFFFFFF, 0), (0xECEEF0FF, 0.55), (0xD4D7DBFF, 1)])],
                                  shadows: [.inset(0, 1, 0, 0, 0xFFFFFFFF), .inset(0, -2, 0, 0, 0x00000024),
                                            .outer(0, 0, 0, 1, 0x000000FF), .outer(0, 4, 10, 0, 0x00000099)])
                        .equatable()
                    EndgameStarShape()
                        .fill(PublicColor.onLit)
                        .frame(width: iconSize, height: iconSize)
                }
                .publicCastShadow(EndgameStyle.litStarHalo, radius: 14, shape: .rounded(EndgameStyle.ceremonyLitStarRadius))
                .publicCastShadow(palette.horizon.opacity(0.35), radius: 28, shape: .rounded(EndgameStyle.ceremonyLitStarRadius))
            } else if isLit {
                ZStack {
                    PublicSurface.metalKey(shape: .rounded(EndgameStyle.ceremonyStarRadius)).equatable()
                    EndgameStarShape()
                        .fill(isFresh ? PublicColor.white : PublicColor.text)
                        .frame(width: iconSize, height: iconSize)
                }
                .publicCastShadow(isFresh ? PublicColor.white.opacity(0.16) : .clear, radius: 8, shape: .rounded(EndgameStyle.ceremonyStarRadius))
            } else {
                ZStack {
                    PublicSurface(shape: .rounded(EndgameStyle.ceremonyStarRadius), paints: [.solid(PublicColor.recess)],
                                  shadows: [.inset(0, 1, 3, 0, 0x000000B3), .outer(0, 0, 0, 1, 0x000000FF),
                                            .outer(0, 0, 10, 0, 0xFFB40026)])
                        .equatable()
                    EndgameStarShape()
                        .fill(EndgameStyle.socketAmberInk)
                        .frame(width: iconSize, height: iconSize)
                }
            }
        }
        .frame(width: side, height: side)
        .scaleEffect(isPressed && !reduceMotion ? 0.86 : 1.0)
        .accessibilityHidden(true)
    }
}

enum EndgameAfterglowPipTone {
    case existing, fresh, pending
}

struct EndgameAfterglowPip: View {
    let tone: EndgameAfterglowPipTone

    var body: some View {
        switch tone {
        case .existing:
            RoundedRectangle(cornerRadius: EndgameStyle.pipRadius)
                .fill(PublicColor.text)
                .frame(width: 14, height: 6)
        case .fresh:
            RoundedRectangle(cornerRadius: EndgameStyle.pipRadius)
                .fill(PublicColor.white)
                .frame(width: 14, height: 6)
                .publicCastShadow(EndgameStyle.litPipGlow, radius: 4, shape: .continuous(EndgameStyle.pipRadius))
        case .pending:
            RoundedRectangle(cornerRadius: EndgameStyle.pipRadius)
                .fill(EndgameStyle.socketAmberInk)
                .frame(width: 14, height: 6)
                .publicCastShadow(EndgameStyle.socketAmberHalo, radius: 4, shape: .continuous(EndgameStyle.pipRadius))
        }
    }
}

struct EndgameAfterglowTriptych: View {
    let plan: EndgameAfterglowPlan
    let revealed: Int
    let height: CGFloat
    let reduceMotion: Bool

    var body: some View {
        ZStack(alignment: .top) {
            HStack(spacing: 3) {
                ForEach(Array(plan.bosses.prefix(3).enumerated()), id: \.element.id) { idx, boss in
                    panel(boss: boss, revealed: idx < revealed)
                }
            }
            .background(PublicColor.ground)
            .frame(height: height)
            .clipped()

            LinearGradient(
                stops: [
                    .init(color: PublicColor.ground.opacity(0.90), location: 0),
                    .init(color: PublicColor.ground.opacity(0.60), location: 0.45),
                    .init(color: PublicColor.ground.opacity(0), location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 100)
        }
        .frame(height: height)
    }

    private func panel(boss: EndgameBossCard, revealed: Bool) -> some View {
        let palette = EndgameStagePalette.forAttribute(boss.weaknesses.first)
        return ZStack(alignment: .bottom) {
            EndgameBossStage(url: boss.art, name: boss.shortName, weakness: boss.weaknesses.first, mode: .triptych)
            VStack(spacing: 3) {
                if plan.isNewBest(boss: boss.name) {
                    Text("NEW BEST")
                        .publicText(EndgameStyle.newBestBadge)
                        .publicGlow(palette.horizon.opacity(0.8), radius: 4)
                }
                EndgameStars(lit: boss.run?.stars ?? 0, size: 14, spacing: 4)
                PublicFigure(EndgameFormat.number(boss.run?.score ?? 0), style: EndgameStyle.ceremonyTriptychScore)
                    .publicGlow(PublicColor.black.opacity(0.8), radius: 2, y: 1)
            }
            .padding(.bottom, 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .offset(y: revealed || reduceMotion ? 0 : 26)
        .opacity(revealed ? 1 : 0)
    }
}
