import Foundation
import StationCore

extension PullsBoard {
    struct Featured: Hashable, Sendable {
        let agent: AgentID
        let name: String
        let art: URL?
        let attribute: Attribute?
        let detail: String
        let target: String?
        let tone: Tone
    }

    static func featured(_ banner: SignalBanner, context: PullsContext, targets: [Target]) -> Featured? {
        guard let name = banner.featuredS.first, let agent = context.catalog.agent(named: name) else { return nil }
        let target = targets.first { $0.target.agent == agent.id && $0.target.channel == .exclusive }
        let kind = "\(agent.attribute.rawValue) \(agent.specialty.rawValue)"
        let label = target.map { "Target \($0.number)" }
        return Featured(agent: agent.id, name: agent.name, art: context.art(agent.portrait), attribute: agent.attribute,
                        detail: kind, target: label, tone: target?.tone ?? .text)
    }

    struct OnNow: Hashable, Sendable {
        struct Card: Hashable, Sendable {
            let agent: Featured
            let wEngine: Featured?
        }

        let detail: String
        let cards: [Card]
        let aRank: [String]
        let aRankDetail: String

        init?(_ context: PullsContext, targets: [Target]) {
            guard let current = context.schedule.current else { return nil }
            let exclusive = current.banners.filter { $0.channel == .exclusive }
            let engines = current.banners.filter { $0.channel == .wEngine }
            cards = exclusive.compactMap { banner in
                guard let agent = PullsBoard.featured(banner, context: context, targets: targets) else {
                    return nil
                }
                let engine = context.catalog.signatureWEngine(of: agent.agent).flatMap { engine in
                    engines.contains { $0.featuredS.first == engine.name } ? engine : nil
                }
                return Card(agent: agent, wEngine: engine.map { engine in
                    let target = targets.first { $0.target.agent == agent.agent && $0.target.channel == .wEngine }
                    return Featured(agent: agent.agent, name: engine.name, art: context.art(engine.icon),
                                    attribute: nil, detail: "W-Engine", target: target.map { "Target \($0.number)" },
                                    tone: target?.tone ?? .text)
                })
            }
            guard !cards.isEmpty else { return nil }
            detail = "Phase \(current.number) · until \(context.format.day(current.interval.end))"
            let lists = exclusive.map(\.featuredA)
            let names = lists.flatMap(\.self).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            aRank = names.map { context.catalog.agent(named: $0)?.name ?? $0 }
            aRankDetail = Set(lists).count == 1 && lists.count > 1
                ? "Featured A-rank on \(lists.count == 2 ? "both" : "every banner")" : "Featured A-rank"
        }

        var aRankTitle: String {
            guard aRank.count > 1, let last = aRank.last else { return aRank.joined() }
            return aRank.dropLast().joined(separator: ", ") + " and " + last
        }
    }

    struct NextPhase: Hashable, Sendable {
        struct Row: Hashable, Sendable {
            let agent: Featured
            let banner: String
            let addable: PullTarget?
        }

        let title: String
        let detail: String
        let rows: [Row]

        init?(_ context: PullsContext, targets: [Target]) {
            guard let next = context.schedule.next else { return nil }
            rows = next.banners.filter { $0.channel == .exclusive }.compactMap { banner in
                guard let agent = PullsBoard.featured(banner, context: context, targets: targets) else {
                    return nil
                }
                return Row(agent: agent, banner: banner.name,
                           addable: agent.target == nil ? PullTarget(agent: agent.agent, copy: .mindscape(0)) : nil)
            }
            guard !rows.isEmpty else { return nil }
            title = next.version == context.schedule.current?.version ? "Phase \(next.number)" : "Version \(next.version)"
            detail = "\(context.format.day(next.interval.start)) – \(context.format.day(next.interval.end))"
        }
    }
}
