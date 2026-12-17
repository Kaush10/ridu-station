import Foundation
import StationCore
import StationDesignKit
import SwiftUI

enum EventsArt: Hashable {
    case cover(URL)
    case reward(URL)
    case polychrome
    case none

    init(_ event: PublicEventRow, catalog: PublicCatalog, companion: PublicCompanionState = PublicCompanionState(),
         fallbackCover: URL? = nil) {
        if let staticCover = companion.staticEventCover(for: event) {
            self = .cover(staticCover)
            return
        }
        if let cover = event.cover, !Self.isGIF(cover) {
            self = .cover(cover)
            return
        }
        let rewardArt = Self.reward(event.rewards, catalog: catalog)
        if rewardArt != .none {
            self = rewardArt
            return
        }
        if let fallbackCover, EventArtwork.isStatic(fallbackCover) {
            self = .cover(fallbackCover)
        } else {
            self = .none
        }
    }

    static func activityIcon(_ kind: EventKind.DoubleDrop) -> URL? {
        // Area Patrol is the renamed Routine Cleanup and still uses its map icon.
        let path = switch kind {
        case .areaPatrol, .routineCleanup: "9/98/Icon_Map_Routine_Cleanup.png"
        case .combatSimulation: "2/29/Icon_Map_Combat_Simulation.png"
        }
        return URL(string: "https://static.wikia.nocookie.net/zenless-zone-zero/images/\(path)/revision/latest")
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

    static func version(_ board: EventsBoard, companion: PublicCompanionState = PublicCompanionState()) -> URL? {
        if let cover = board.versionCover, EventArtwork.isStatic(cover) {
            return cover
        }
        let active = board.toClaim + board.claimed + board.runningNow
        let staticCover = active.compactMap { row -> (PublicEventRow, URL)? in
            guard let url = companion.staticEventCover(for: row) else { return nil }
            return (row, url)
        }.max { $0.0.ends.timeIntervalSince($0.0.starts) < $1.0.ends.timeIntervalSince($1.0.starts) }?.1
        if let staticCover { return staticCover }
        return active.filter { $0.cover != nil && !Self.isGIF($0.cover!) }
            .max { $0.ends.timeIntervalSince($0.starts) < $1.ends.timeIntervalSince($1.starts) }?.cover
            ?? board.versionCover
    }

    static func isGIF(_ url: URL) -> Bool {
        let sourceName = url.pathComponents.prefix(while: { $0 != "revision" }).last
        return sourceName.map { ($0 as NSString).pathExtension.lowercased() == "gif" } ?? false
    }
}

struct EventsScreenArt: View {
    let art: EventsArt
    let radius: CGFloat
    var depth: CRTDepth = .strip
    var focus: UnitPoint = UnitPoint(x: 0.5, y: 0.4)
    var remoteArt = true

    var body: some View {
        artwork
            .backgroundPreferenceValue(EventsArtMissing.self) { missing in
                if missing { EventsFallbackArt() }
            }
            .background(LinearGradient(colors: [PublicColor.artGround, PublicColor.recess], startPoint: .top, endPoint: .bottom))
            .clipShape(.rect(cornerRadius: radius))
            .crtGlass(radius: radius, depth: depth)
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var artwork: some View {
        switch art {
        case .cover(let url):
            PublicRemoteImage(remoteArt ? url : nil, focus: focus) { EventsArtMissingMarker() }
        case .reward(let url):
            fitted(share: 34 / 44) {
                PublicRemoteImage(remoteArt ? url : nil, fit: true) { EventsArtMissingMarker() }
            }
        case .polychrome:
            fitted(share: 30 / 44) { PolychromeGlyph() }
        case .none:
            EventsArtMissingMarker()
        }
    }

    private func fitted(share: CGFloat, @ViewBuilder art: () -> some View) -> some View {
        let art = art()
        return GeometryReader { box in
            let side = min(box.size.width, box.size.height) * share
            art.frame(width: side, height: side).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct RiduStrollStickerView: View {
    let role: RiduStrollRole
    let size: CGFloat
    let companion: PublicCompanionState
    let remoteArt: Bool

    var url: URL? {
        guard remoteArt else { return nil }
        return companion.stickerURL(for: role)
    }

    var body: some View {
        if let url {
            PublicRemoteImage(url, fit: true)
                .frame(width: size, height: size)
                .shadow(color: PublicColor.black.opacity(0.7), radius: 9, y: 10)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
