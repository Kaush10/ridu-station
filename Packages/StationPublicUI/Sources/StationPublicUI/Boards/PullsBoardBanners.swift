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

    /// Paper `1FTB-1`, `1FTV-1`.
    struct Head: Hashable, Sendable {
        struct Ruler: Hashable, Sendable {
            struct Mark: Hashable, Sendable {
                let text: String
                let at: Double
                let isNow: Bool
            }

            let segments: [ClosedRange<Double>]
            let now: Double
            let marks: [Mark]
        }

        let phaseLabel: String
        let left: TimeInterval
        let nextLabel: String
        let nextDay: String
        let ruler: Ruler?
        let pair: [Featured]
        let pullsNow: Int
        let byHorizon: Int
        let horizonLabel: String

        var added: Int { byHorizon - pullsNow }

        init?(_ context: PullsContext, forecast: PullsForecast) {
            let schedule = context.schedule
            guard let current = schedule.current else { return nil }
            phaseLabel = "V\(current.version) · PHASE \(current.number)"
            left = current.interval.end.timeIntervalSince(context.now)
            if let next = schedule.next, next.version == current.version {
                nextLabel = "PHASE \(next.number)"
                nextDay = context.format.day(next.interval.start)
            } else {
                nextLabel = "VERSION ENDS"
                nextDay = schedule.versionEnds.map(context.format.day) ?? ""
            }
            ruler = Self.ruler(context)
            pair = current.banners.filter { $0.channel == .exclusive }.prefix(2).compactMap { banner in
                PullsBoard.featured(banner, context: context, targets: forecast.targets, odds: true)
            }
            pullsNow = context.walletNow
            byHorizon = forecast.byHorizon
            horizonLabel = context.format.day(forecast.horizon)
        }

        private static func ruler(_ context: PullsContext) -> Ruler? {
            let schedule = context.schedule
            guard let current = schedule.current, let end = schedule.versionEnds else { return nil }
            let phases = [current] + [schedule.next].compactMap(\.self).filter { $0.version == current.version }
            let start = phases[0].interval.start
            let total = end.timeIntervalSince(start)
            guard total > 0 else { return nil }
            func at(_ date: Date) -> Double { min(1, max(0, date.timeIntervalSince(start) / total)) }
            let segments = phases.map { at($0.interval.start)...at($0.interval.end) }
            var marks = [Ruler.Mark(text: context.format.day(start), at: 0, isNow: false),
                         Ruler.Mark(text: "Now", at: at(context.now), isNow: true)]
            for phase in phases.dropFirst() {
                marks.append(Ruler.Mark(text: context.format.day(phase.interval.start), at: at(phase.interval.start),
                                        isNow: false))
            }
            marks.append(Ruler.Mark(text: "Ends \(context.format.day(end))", at: 1, isNow: false))
            return Ruler(segments: segments, now: at(context.now), marks: marks)
        }
    }

    static func featured(_ banner: SignalBanner, context: PullsContext, targets: [Target], odds: Bool) -> Featured? {
        guard let name = banner.featuredS.first, let agent = context.catalog.agent(named: name) else { return nil }
        let target = targets.first { $0.target.agent == agent.id && $0.target.channel == .exclusive }
        let kind = "\(agent.attribute.rawValue) \(agent.specialty.rawValue)"
        let label = target.map { "Target \($0.number)" + (odds ? " · \($0.percent)%" : "") }
        return Featured(agent: agent.id, name: agent.name, art: context.art(agent.portrait), attribute: agent.attribute,
                        detail: odds ? label ?? kind : kind, target: label, tone: target?.tone ?? .text)
    }

    /// Paper `1EQ2-1`.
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
                guard let agent = PullsBoard.featured(banner, context: context, targets: targets, odds: false) else {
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

        var aRankTitle: String { Shortfall.list(aRank) }
    }

    /// Paper `1F9X-1`.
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
                guard let agent = PullsBoard.featured(banner, context: context, targets: targets, odds: false) else {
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
