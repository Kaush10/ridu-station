import Foundation
import StationCore

struct EventsTimeline: Equatable {
    struct StaticKey: Equatable {
        let timeline: EventsBoard.Timeline?
        let region: ServerRegion
        let catalog: PublicCatalog
    }

    private struct StaticParts {
        let domain: ClosedRange<Date>
        let ticks: [PlayheadTick]
        let ruler: [PlayheadTick]
        let endgameLane: PlayheadLane?
        let dropsLane: PlayheadLane?
        let bannersLane: PlayheadLane?
        let eventsLane: PlayheadLane?
        let weeklyResets: [Date]
        let validFrom: Date
        let validUntil: Date
    }

    @MainActor final class Memo {
        private var staticCache: (key: StaticKey, parts: StaticParts?)?
        private var last: (key: StaticKey, now: Date, value: EventsTimeline?)?

        func value(for board: EventsBoard, inputs: PublicInputs, format: EventsFormat) -> EventsTimeline? {
            let key = StaticKey(timeline: board.timeline, region: inputs.region, catalog: inputs.catalog)
            let now = inputs.now
            if let last, last.key == key, last.now == now {
                return last.value
            }
            let parts: StaticParts?
            if let cached = staticCache, cached.key == key {
                if let p = cached.parts, now >= p.validFrom, now < p.validUntil {
                    parts = p
                } else if cached.parts == nil, board.timeline == nil {
                    parts = nil
                } else {
                    parts = board.timeline.map {
                        EventsTimeline.buildStatic($0, now: now, format: format) { banner in
                            banner.featured.first.flatMap { inputs.catalog.agent(named: $0)?.portrait }
                        }
                    }
                    staticCache = (key, parts)
                }
            } else {
                parts = board.timeline.map {
                    EventsTimeline.buildStatic($0, now: now, format: format) { banner in
                        banner.featured.first.flatMap { inputs.catalog.agent(named: $0)?.portrait }
                    }
                }
                staticCache = (key, parts)
            }
            let built: EventsTimeline? = parts.map { p in
                var lanes: [PlayheadLane] = []
                lanes.reserveCapacity(5)
                if let endgame = p.endgameLane { lanes.append(endgame) }
                if let weekly = EventsTimeline.weeklyRow(p.weeklyResets, now: now, until: p.domain.upperBound, format: format) {
                    lanes.append(PlayheadLane(id: "weekly", kicker: "Weekly", rows: [weekly]))
                }
                if let drops = p.dropsLane { lanes.append(drops) }
                if let banners = p.bannersLane { lanes.append(banners) }
                if let events = p.eventsLane { lanes.append(events) }
                return EventsTimeline(domain: p.domain, ticks: p.ticks, ruler: p.ruler, lanes: lanes)
            }
            last = (key, now, built)
            return built
        }
    }

    let domain: ClosedRange<Date>
    let ticks: [PlayheadTick]
    let ruler: [PlayheadTick]
    let lanes: [PlayheadLane]

    private init(domain: ClosedRange<Date>, ticks: [PlayheadTick], ruler: [PlayheadTick], lanes: [PlayheadLane]) {
        self.domain = domain
        self.ticks = ticks
        self.ruler = ruler
        self.lanes = lanes
    }

    init(_ timeline: EventsBoard.Timeline, now: Date, format: EventsFormat, art: (EventsBoard.Banner) -> URL?) {
        let p = Self.buildStatic(timeline, now: now, format: format, art: art)
        var lanes: [PlayheadLane] = []
        lanes.reserveCapacity(5)
        if let endgame = p.endgameLane { lanes.append(endgame) }
        if let weekly = Self.weeklyRow(p.weeklyResets, now: now, until: p.domain.upperBound, format: format) {
            lanes.append(PlayheadLane(id: "weekly", kicker: "Weekly", rows: [weekly]))
        }
        if let drops = p.dropsLane { lanes.append(drops) }
        if let banners = p.bannersLane { lanes.append(banners) }
        if let events = p.eventsLane { lanes.append(events) }
        self.init(domain: p.domain, ticks: p.ticks, ruler: p.ruler, lanes: lanes)
    }

    private static func buildStatic(_ timeline: EventsBoard.Timeline, now: Date, format: EventsFormat,
                                    art: (EventsBoard.Banner) -> URL?) -> StaticParts {
        var validFrom = Date.distantPast
        var validUntil = Date.distantFuture
        func bound(_ date: Date) {
            if date <= now {
                if date > validFrom { validFrom = date }
            } else if date < validUntil {
                validUntil = date
            }
        }
        let domain = format.startOfDay(timeline.span.start)...max(format.startOfDay(timeline.span.start),
                                                                    format.startOfDay(timeline.span.end))
        let seams = timeline.weeklyResets.filter { domain.contains($0) }
        let ticks = Self.labels(seams, startMonth: nil, format: format)
        let ruler = [PlayheadTick(domain.lowerBound, format.day(domain.lowerBound))]
            + Self.labels(seams, startMonth: format.month(domain.lowerBound), format: format)

        for deadline in timeline.endgame {
            bound(deadline.closes)
            bound(deadline.closes.addingTimeInterval(-urgentWindow))
        }
        let endgameRows = timeline.endgame.map { Self.endgameRow($0, now: now, until: domain.upperBound, format: format) }
        let endgameLane = endgameRows.isEmpty ? nil : PlayheadLane(id: "endgame", kicker: "Endgame", rows: endgameRows)

        let drops = timeline.doubleDrops.map { drop in
            PlayheadItem(id: drop.id, start: drop.window.start, end: drop.window.end,
                         kind: .boost(text: "2×", active: drop.isActive),
                         caption: PlayheadCaption(drop.name, upcoming: !drop.isActive))
        }
        let dropsLane = drops.isEmpty ? nil : PlayheadLane.packed(id: "drops", kicker: "2× drops", items: drops)

        let banners = timeline.banners.filter { $0.channel == .exclusive }
            .sorted { ($0.window.start, $0.name) < ($1.window.start, $1.name) }
            .map { banner in
                PlayheadItem(id: banner.id, start: banner.window.start, end: banner.window.end,
                             kind: .banner(name: banner.featured.first ?? banner.name, art: art(banner), focus: .top,
                                           rarity: .s))
            }
        let bannersLane = banners.isEmpty ? nil : PlayheadLane.packed(id: "banners", kicker: "Banners", items: banners)

        for event in timeline.events {
            bound(event.starts)
            bound(event.ends)
        }
        let events = Self.eventItems(timeline.events, now: now)
        let eventsLane = events.isEmpty ? nil : PlayheadLane(id: "events", kicker: "Events", rows: Self.rows(events))

        return StaticParts(domain: domain, ticks: ticks, ruler: ruler,
                           endgameLane: endgameLane, dropsLane: dropsLane,
                           bannersLane: bannersLane, eventsLane: eventsLane,
                           weeklyResets: timeline.weeklyResets,
                           validFrom: validFrom, validUntil: validUntil)
    }

    private static func labels(_ seams: [Date], startMonth: Int?, format: EventsFormat) -> [PlayheadTick] {
        var month = startMonth
        return seams.map { seam in
            let label = format.month(seam) == month ? format.dayOfMonth(seam) : format.day(seam)
            month = format.month(seam)
            return PlayheadTick(seam, label)
        }
    }

    private static func endgameRow(_ deadline: PublicEndgameDeadline, now: Date, until end: Date,
                                   format: EventsFormat) -> [PlayheadItem] {
        let name = EventsFormat.endgameName(deadline), key = name.lowercased().replacingOccurrences(of: " ", with: "-")
        let urgent = !deadline.isComplete && deadline.closes.timeIntervalSince(now) <= urgentWindow
        let when = urgent ? format.weekdayTime(deadline.closes) : format.weekdayDay(deadline.closes)
        var items = [PlayheadItem(id: "\(key)-0", start: deadline.opens, end: deadline.closes,
                                  kind: .bar(urgent ? .urgent : .current),
                                  caption: PlayheadCaption(name, detail: "\(EventsFormat.endgameVerb(deadline)) \(when)",
                                                           urgent: urgent))]
        let length = deadline.closes.timeIntervalSince(deadline.opens)
        guard length >= 86_400 else { return items }
        var start = deadline.closes
        while start < end {
            items.append(PlayheadItem(id: "\(key)-\(items.count)", start: start, end: start.addingTimeInterval(length),
                                      kind: .bar(.upcoming)))
            start = start.addingTimeInterval(length)
        }
        return items
    }

    private static func weeklyRow(_ resets: [Date], now: Date, until end: Date, format: EventsFormat) -> [PlayheadItem]? {
        guard let next = resets.first(where: { $0 > now }) else { return nil }
        let week: TimeInterval = 7 * 86_400
        let countdown = EventsFormat.countdown(next.timeIntervalSince(now)).map { "\($0.value)\($0.unit)" }
            .joined(separator: " ")
        var items = [PlayheadItem(id: "week-0", start: next.addingTimeInterval(-week), end: next, kind: .week(.current),
                                  caption: PlayheadCaption("Reset \(format.weekdayTime(next))", detail: "in \(countdown)"))]
        var start = next
        while start < end {
            items.append(PlayheadItem(id: "week-\(items.count)", start: start, end: start.addingTimeInterval(week),
                                      kind: .week(.upcoming)))
            start = start.addingTimeInterval(week)
        }
        return items
    }

    private static func rows(_ items: [PlayheadItem]) -> [[PlayheadItem]] {
        var rows: [[PlayheadItem]] = []
        for item in items {
            if let index = rows.firstIndex(where: { ($0.last?.end ?? .distantPast).addingTimeInterval(86_400) <= item.start }) {
                rows[index].append(item)
            } else {
                rows.append([item])
            }
        }
        return rows
    }

    private static func eventItems(_ events: [PublicEventRow], now: Date) -> [PlayheadItem] {
        let open = events.filter { !$0.isClaimed && $0.isClaimable }
        var groups: [[PublicEventRow]] = []
        for event in open {
            if let index = groups.firstIndex(where: { $0[0].starts == event.starts && $0[0].ends == event.ends }) {
                groups[index].append(event)
            } else {
                groups.append([event])
            }
        }
        return groups
            .sorted { ($0[0].starts, $1[0].ends) < ($1[0].starts, $0[0].ends) }
            .map { group in
                PlayheadItem(id: group[0].id, start: group[0].starts, end: group[0].ends,
                             kind: .event(text: group.map { EventsFormat.capsuleName($0.name) }.joined(separator: " · "),
                                          toClaim: group[0].starts <= now))
            }
    }
}
