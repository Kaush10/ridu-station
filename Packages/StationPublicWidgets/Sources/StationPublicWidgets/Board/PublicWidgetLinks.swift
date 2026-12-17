import Foundation
import StationCore
import StationPublicUI

/// Where a tap lands in the app. Links name a place only: never a UID, so a tap keeps the app's selected account.
enum PublicWidgetLinks {
    static let battery = PublicLink(root: .today, detent: .medium, extras: ["deck": "battery"]).url()
    static let endgame = PublicLink.url(to: .endgame)
    static func url(for content: PublicLiveActivity.Content) -> URL {
        switch content {
        case .battery: battery
        case .endgame: endgame
        }
    }
}
