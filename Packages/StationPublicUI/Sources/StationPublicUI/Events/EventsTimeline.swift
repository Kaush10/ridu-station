import Foundation
import StationCore

struct EventsTimeline: Equatable {
    struct MemoInput: Equatable {
        let timeline: EventsBoard.Timeline?
        let now: Date
        let region: ServerRegion
        let catalogStamp: Date
    }

    @MainActor final class Memo {
        private var memo = StationLiveMemo<MemoInput, EventsTimeline?>()

        func value(for board: EventsBoard, inputs: PublicInputs, format: EventsFormat) -> EventsTimeline? {
            let key = MemoInput(timeline: board.timeline, now: inputs.now, region: inputs.region,
                                catalogStamp: inputs.catalog.generatedAt)
            return memo.value(for: key) {
                board.timeline.map {
                    EventsTimeline($0, now: inputs.now, format: format) { banner in
                        banner.featured.first.flatMap { inputs.catalog.agent(named: $0)?.portrait }
                    }
                }
            }
        }
    }

    let domain: ClosedRange<Date>
    let ticks: [PlayheadTick]
    let ruler: [PlayheadTick]
    let lanes: [PlayheadLane]

    init(_ timeline: EventsBoard.Timeline, now: Date, format: EventsFormat, art: (EventsBoard.Banner) -> URL?) {
        let domain = format.startOfDay(timeline.span.start)...max(format.startOfDay(timeline.span.start),
                                                                    format.startOfDay(timeline.span.end))
        self.domain = domain
        let seams = timeline.weeklyResets.filter { domain.contains($0) }
        ticks = Self.labels(seams, startMonth: nil, format: format)
        ruler = [PlayheadTick(domain.lowerBound, format.day(domain.lowerBound))]
            + Self.labels(seams, startMonth: format.month(domain.lowerBound), format: format)

        var lanes: [PlayheadLane] = []
        let endgame = timeline.endgame.map { Self.endgameRow($0, now: now, until: domain.upperBound, format: format) }
        if !endgame.isEmpty { lanes.append(PlayheadLane(id: "endgame", kicker: "Endgame", rows: endgame)) }
        if let weekly = Self.weeklyRow(timeline.weeklyResets, now: now, until: domain.upperBound, format: format) {
            lanes.append(PlayheadLane(id: "weekly", kicker: "Weekly", rows: [weekly]))
        }
        let drops = timeline.doubleDrops.map { drop in
            PlayheadItem(id: drop.id, start: drop.window.start, end: drop.window.end,
                         kind: .boost(text: "2×", active: drop.isActive),
                         caption: PlayheadCaption(drop.name, upcoming: !drop.isActive))
        }
        if !drops.isEmpty { lanes.append(.packed(id: "drops", kicker: "2× drops", items: drops)) }
        let banners = timeline.banners.filter { $0.channel == .exclusive }
            .sorted { ($0.window.start, $0.name) < ($1.window.start, $1.name) }
            .map { banner in
                PlayheadItem(id: banner.id, start: banner.window.start, end: banner.window.end,
                             kind: .banner(name: banner.featured.first ?? banner.name, art: art(banner), focus: .top,
                                           rarity: .s))
            }
        if !banners.isEmpty { lanes.append(.packed(id: "banners", kicker: "Banners", items: banners)) }
        let events = Self.eventItems(timeline.events, now: now)
        if !events.isEmpty { lanes.append(PlayheadLane(id: "events", kicker: "Events", rows: Self.rows(events))) }
        self.lanes = lanes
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
