import StationCore
import SwiftUI

struct TodayBroadcastChannel: Identifiable {
    enum ID: String {
        case version = "CH 01"
        case endgame = "CH 02"
        case banners = "CH 03"

        var label: String {
            switch self {
            case .version: "Version"
            case .endgame: "Endgame"
            case .banners: "Banners"
            }
        }
    }

    enum Picture {
        case version(URL?)
        case endgame(Endgame)
        case banners([Signal])
    }

    let picture: Picture
    let kicker: String
    let title: String
    let ends: Date

    var id: ID {
        switch picture {
        case .version: .version
        case .endgame: .endgame
        case .banners: .banners
        }
    }

    var label: String { id.label }

    var destination: PublicRoot? {
        switch id {
        case .version: nil
        case .endgame: .endgame
        case .banners: .events
        }
    }

    static func channels(in inputs: PublicInputs) -> [Self] {
        var channels: [Self] = []
        if let feed = inputs.events?.content, feed.versionWindow.status(at: inputs.now, on: inputs.region) == .active {
            channels.append(Self(picture: .version(inputs.remoteArt ? feed.versionCover : nil),
                                 kicker: "Version \(feed.version)", title: feed.versionName,
                                 ends: feed.versionWindow.interval(on: inputs.region).end))
        }
        let shiyu = inputs.activeShiyuCycles.min { $0.closes < $1.closes }
        let assault = inputs.activeAssaultCycles.min { $0.closes < $1.closes }
        let scores = Endgame(shiyu: shiyu?.outcome, assault: assault, remoteArt: inputs.remoteArt)
        // A missing account read can still have a public reset. A completed cycle still counts down.
        let shiyuEnd = shiyu?.closes ?? inputs.catalog.endgame.shiyuWindow(at: inputs.now, on: inputs.region).closes
        let assaultEnd = assault?.closes ?? inputs.scheduledAssault?.closes
        channels.append(Self(picture: .endgame(scores), kicker: "Endgame", title: scores.description,
                             ends: min(shiyuEnd, assaultEnd ?? shiyuEnd)))
        if let banners = bannerChannel(in: inputs) { channels.append(banners) }
        return channels
    }

    struct Endgame {
        let shiyuLabel: String
        let shiyuValue: String
        let stars: Int?
        let adversity: Bool
        let remoteArt: Bool

        init(shiyu: ShiyuCycle.Outcome?, assault: AssaultCycle?, remoteArt: Bool) {
            self.remoteArt = remoteArt
            switch shiyu {
            case .cleared(_, _, let score?):
                shiyuLabel = "Highest score"
                shiyuValue = TodayFormat.number(score)
            case .cleared(let rating, _, nil):
                shiyuLabel = "Rank"
                shiyuValue = rating.rawValue
            case .reached(let frontier):
                shiyuLabel = "Frontier"
                shiyuValue = String(frontier)
            case .notAttempted, nil:
                shiyuLabel = "Highest score"
                shiyuValue = shiyu == nil ? "—" : "0"
            }
            adversity = (assault?.stars ?? 0) >= AssaultCycle.maxStars
            stars = adversity ? (assault?.hardChallenges.map(\.stars).max() ?? 0) : assault?.stars
        }

        var limit: Int { adversity ? 3 : AssaultCycle.maxStars }
        var description: String {
            let result = stars.map { "\($0) of \(limit) stars" } ?? "unavailable"
            return "Shiyu Defense, \(shiyuLabel) \(shiyuValue), Deadly Assault\(adversity ? " Adversity" : ""), \(result)"
        }
    }

    struct Signal {
        let name: String
        let art: URL?
        let face: AgentArtFace?
        let tint: Color

        init(_ name: String, in inputs: PublicInputs) {
            let agent = inputs.catalog.agent(named: name)
            self.name = agent?.name ?? name
            let face = agent.flatMap { inputs.catalog.artFace(for: $0.id) }
            self.face = face
            tint = Attribute.tint(agent?.attribute, sub: agent?.subAttribute)
            let url = agent.map { face == nil ? $0.circleIcon : $0.portrait }
                ?? inputs.catalog.wEngines.first { $0.name == name }?.icon
            art = inputs.remoteArt ? url : nil
        }
    }

    private static func bannerChannel(in inputs: PublicInputs) -> Self? {
        let active = (inputs.banners?.content ?? []).filter { $0.window.status(at: inputs.now, on: inputs.region) == .active }
        // A patch-long banner may still be active when a new set launches. Compare actual server starts first.
        func starts(_ banner: SignalBanner) -> Date { banner.window.start.instant(on: inputs.region) }
        guard let latest = active.max(by: { (starts($0), $0.phase) < (starts($1), $1.phase) }) else { return nil }
        let release = active.filter { starts($0) == starts(latest) && $0.phase == latest.phase }
        let agents = release.filter { $0.channel == .exclusive }
        let banners = agents.isEmpty ? release : agents
        guard let ends = banners.map({ $0.window.end.instant(on: inputs.region) }).min() else { return nil }
        var seen = Set<String>()
        let signals = banners.flatMap { $0.featuredS.isEmpty ? [$0.name] : $0.featuredS }
            .map { Signal($0, in: inputs) }.filter { seen.insert($0.name).inserted }
        return Self(picture: .banners(signals), kicker: "Signal Search",
                    title: signals.map(\.name).joined(separator: " · "), ends: ends)
    }
}
