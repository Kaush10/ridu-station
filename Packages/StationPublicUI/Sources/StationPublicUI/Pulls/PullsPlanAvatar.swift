import StationCore
import StationDesignKit
import SwiftUI

struct PullsPlanAvatar: View {
    let avatar: PullsBoard.Avatar
    let size: CGFloat

    var body: some View {
        let aperture = size - 12
        ZStack {
            Circle().fill(
                LinearGradient(colors: [PublicColor.machined, PublicColor.black, PublicColor.detail],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            )
            ZStack {
                Circle().fill(PublicColor.lcdGlass)
                Image(systemName: avatar.kind == .none ? "plus" : "person.crop.circle.fill")
                    .fixedPublicFont(.symbol(size * 0.29, .medium))
                    .foregroundStyle(avatar.kind == .none ? PublicColor.text : PublicColor.muted)
                PublicRemoteImage(avatar.art, focus: .top, fit: isChibi)
                    .clipShape(.circle)
            }
            .frame(width: aperture, height: aperture)
            .crtGlass(radius: aperture / 2, depth: .tile)
            .clipShape(.circle)
        }
        .frame(width: size, height: size)
        .accessibilityLabel(avatar.title)
    }

    private var isChibi: Bool {
        if case .riduStroll = avatar.kind { return true }
        return false
    }
}
