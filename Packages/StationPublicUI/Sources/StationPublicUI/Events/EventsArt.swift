import Foundation
import StationCore
import StationDesignKit
import SwiftUI

enum EventsArt: Hashable {
    case cover(URL)
    case reward(URL)
    case polychrome
    case none

    init(_ event: PublicEventRow, catalog: PublicCatalog) {
        if let cover = event.cover {
            self = .cover(cover)
        } else {
            self = Self.reward(event.rewards, catalog: catalog)
        }
    }

    static func reward(_ rewards: [String], catalog: PublicCatalog) -> EventsArt {
        for reward in rewards {
            if let url = art(named: reward, catalog: catalog) { return .reward(url) }
        }
        return rewards.contains { $0.contains("Polychrome") } ? .polychrome : .none
    }

    static func art(named name: String, catalog: PublicCatalog) -> URL? {
        let same = { (other: String) in other.caseInsensitiveCompare(name) == .orderedSame }
        if let bangboo = catalog.bangboos.first(where: { same($0.name) }), let portrait = bangboo.portrait { return portrait }
        if let agent = catalog.agent(named: name) { return agent.portrait }
        return catalog.wEngines.first { same($0.name) }?.icon
    }

    static func version(_ board: EventsBoard) -> URL? {
        (board.toClaim + board.claimed).filter { $0.cover != nil }
            .max { $0.ends.timeIntervalSince($0.starts) < $1.ends.timeIntervalSince($1.starts) }?.cover
    }
}

/// Paper `1D98-1`.
struct EventsScreenArt: View {
    let art: EventsArt
    let radius: CGFloat
    var depth: CRTDepth = .strip

    var body: some View {
        switch art {
        case .cover(let url):
            CRTArt(url, focus: UnitPoint(x: 0.5, y: 0.4), radius: radius, depth: depth)
        case .reward(let url):
            screen(share: 34 / 44) { PublicRemoteImage(url, fit: true) }
        case .polychrome:
            screen(share: 30 / 44) { PolychromeGlyph() }
        case .none:
            screen(share: 0) { EmptyView() }
        }
    }

    private func screen(share: CGFloat, @ViewBuilder art: () -> some View) -> some View {
        let art = art()
        return Color.clear
            .overlay {
                GeometryReader { box in
                    let side = min(box.size.width, box.size.height) * share
                    art.frame(width: side, height: side).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(LinearGradient(colors: [PublicColor.artGround, PublicColor.recess], startPoint: .top, endPoint: .bottom),
                        in: .rect(cornerRadius: radius))
            .clipShape(.rect(cornerRadius: radius))
            .crtGlass(radius: radius, depth: depth)
            .accessibilityHidden(true)
    }
}
