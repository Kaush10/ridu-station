import Foundation
import StationPublicUI

/// Where a tap lands in the app. Links name a place only: never a UID, so a tap keeps the app's selected account.
enum PublicWidgetLinks {
    static let battery = PublicLink(root: .today, detent: .medium, extras: ["deck": "battery"]).url()
    static let dailies = PublicLink.url(to: .today)
    static let endgame = PublicLink.url(to: .endgame)
    static let events = PublicLink.url(to: .events)

    /// The whole face's link. Medium faces put their second place in a `Link` of its own.
    static func url(for kind: PublicWidgetKind, size: PublicWidgetSize, face: PublicWidgetFace) -> URL {
        switch kind {
        // The inline battery line gives way to a running double drop.
        case .battery: size == .inline && face.doubleDrop != nil ? events : battery
        case .dailyWeekly: dailies
        case .endgameEvents: endgame
        case .doubleDrop: events
        }
    }

    static func url(for content: PublicLiveActivity.Content) -> URL {
        switch content {
        case .battery: battery
        case .endgame: endgame
        case .doubleDrop: events
        }
    }
}
