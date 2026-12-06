import Foundation

extension HoYoLABPublicClient {
    private static let historyUTCOffset = 8 * 3600

    public func activityBackfill(for role: GameRole, includeCheckInHistory: Bool = true) async -> PlayActivityBackfill? {
        let readAt = now()
        let months: [PolychromeLedger.MonthID]
        do {
            let envelope = try await transport.perform(.ledgerMonth, query: ledgerQuery(for: role))
            months = try envelope.nullablePayload(WireLedgerMonths.self)?.months ?? []
        } catch {
            return nil
        }
        var income: [WireLedgerIncome] = []
        var awards: [WireClaimedAward] = []
        var failure: HoYoLABError?
        var exhausted = true
        for month in months {
            do throws(HoYoLABError) {
                let history = try await ledgerIncome(for: role, month: month)
                income += history.items
                exhausted = exhausted && history.exhausted
            } catch {
                failure = error
                if error.isGlobalFailure || error == .cancelled { break }
            }
        }
        if includeCheckInHistory, failure != .cancelled, failure?.isGlobalFailure != true {
            do throws(HoYoLABError) {
                let history = try await historyPages(pageSize: 10, pageLimit: 12) { (page) async throws(HoYoLABError) in
                    let query = Self.checkInQuery + [URLQueryItem(name: "current_page", value: String(page))]
                    let envelope = try await transport.perform(.checkInHistory, query: query)
                    return try envelope.nullablePayload(WireHistoryPage<WireClaimedAward>.self)
                }
                awards = history.items
                exhausted = exhausted && history.exhausted
            } catch {
                failure = error
            }
        }
        guard failure != .cancelled, !Task.isCancelled else { return nil }
        let clock = role.region.clock
        let first = months.last.flatMap { GameDay(year: $0.year, month: $0.month, day: 1) }
            ?? clock.day(containing: readAt).adding(days: -90)
        let days = Self.activityDays(income: income, awards: awards, clock: clock, first: first, through: readAt)
        let completedVersion = failure == nil && exhausted ? PlayActivityBackfill.version : nil
        return PlayActivityBackfill(days: days, completedVersion: completedVersion)
    }

    private func ledgerIncome(for role: GameRole, month: PolychromeLedger.MonthID)
        async throws(HoYoLABError) -> (items: [WireLedgerIncome], exhausted: Bool) {
        let pageSize = 20
        let polychromes = "PolychromesData"
        var currencyType = "1"
        return try await historyPages(pageSize: pageSize, pageLimit: 30) { (page) async throws(HoYoLABError) in
            let query = ledgerQuery(for: role, month: month) + [
                URLQueryItem(name: "current_page", value: String(page)),
                URLQueryItem(name: "page_size", value: String(pageSize)),
            ]
            func request() async throws(HoYoLABError) -> HoYoLABEnvelope {
                try await transport.perform(.ledgerDetail, query: query + [URLQueryItem(name: "type", value: currencyType)])
            }
            var envelope: HoYoLABEnvelope
            do throws(HoYoLABError) {
                envelope = try await request()
            } catch .httpError(400) where page == 1 {
                currencyType = polychromes
                envelope = try await request()
            }
            if page == 1, currencyType == "1" {
                let rejected = envelope.retcode != 0 && HoYoLABError.retcodes[envelope.retcode] == nil
                let returnedType = envelope.optionalPayload(WireHistoryPage<WireLedgerIncome>.self)?.dataType
                if rejected || returnedType.map({ $0 != polychromes }) == true {
                    currencyType = polychromes
                    envelope = try await request()
                }
            }
            let wire = try envelope.nullablePayload(WireHistoryPage<WireLedgerIncome>.self)
            guard wire?.dataType == nil || wire?.dataType == polychromes else { throw .decodeError }
            return wire
        }
    }

    private func historyPages<Item>(
        pageSize: Int, pageLimit: Int, load: (Int) async throws(HoYoLABError) -> WireHistoryPage<Item>?
    ) async throws(HoYoLABError) -> (items: [Item], exhausted: Bool) {
        var items: [Item] = []
        var rowsRead = 0
        for page in 1...pageLimit {
            guard let wire = try await load(page) else { return (items, true) }
            guard wire.currentPage == nil || wire.currentPage == page else { throw .decodeError }
            let batch = wire.list ?? []
            rowsRead += batch.count
            items += batch.compactMap { $0 }
            let hasMore = wire.hasMore ?? wire.total.map { rowsRead < $0 } ?? (batch.count >= pageSize)
            if !hasMore { return (items, true) }
        }
        return (items, false)
    }

    private static func activityDays(
        income: [WireLedgerIncome], awards: [WireClaimedAward], clock: GameClock, first: GameDay, through end: Date
    ) -> [GameDay: PlayActivityBackfill.Day] {
        func eligibleDay(_ text: String?) -> GameDay? {
            guard let text, let instant = historyInstant(text), instant <= end else { return nil }
            let day = clock.day(containing: instant)
            return day >= first ? day : nil
        }
        var days: [GameDay: PlayActivityBackfill.Day] = [:]
        var dailyTotals: [GameDay: Int] = [:]
        var seen: Set<String> = []
        for entry in income {
            guard let amount = entry.num, amount > 0, let day = eligibleDay(entry.time) else { continue }
            if let id = entry.id, !id.isEmpty, !seen.insert(id).inserted { continue }
            days[day] = .partial
            if entry.action == PolychromeLedger.SourceKind.dailyActivity.rawValue {
                dailyTotals[day, default: 0] += min(amount, 60)
            }
        }
        for (day, total) in dailyTotals where total >= 60 { days[day] = .full }
        for award in awards {
            if let day = eligibleDay(award.createdAt), days[day] == nil { days[day] = .partial }
        }
        return days
    }

    private static func historyInstant(_ text: String) -> Date? {
        if let wall = EventTime.WallClock(text) {
            return wall.instant(atUTCOffset: historyUTCOffset)
        }
        return (try? Date.ISO8601FormatStyle().parse(text))
            ?? (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text))
    }
}

private struct WireLedgerMonths: Decodable {
    let optionalMonth: [String?]?
    let dataMonth: String?

    var months: [PolychromeLedger.MonthID] {
        let options = (optionalMonth ?? []).compactMap { $0.flatMap(PolychromeLedger.MonthID.init(wireValue:)) }
        if options.isEmpty, let dataMonth, let month = PolychromeLedger.MonthID(wireValue: dataMonth) {
            return [month]
        }
        return Array(Set(options).sorted(by: >).prefix(3))
    }
}

private struct WireHistoryPage<Item: Decodable>: Decodable {
    let list: [Item?]?
    let currentPage: Int?
    let total: Int?
    let hasMore: Bool?
    let dataType: String?
}

private struct WireLedgerIncome: Decodable {
    let id: String?
    let time: String?
    let num: Int?
    let action: String?

    private enum CodingKeys: String, CodingKey { case id, time, num, action }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? fields.decode(String.self, forKey: .id)) ?? (try? fields.decode(Int.self, forKey: .id)).map(String.init)
        time = try? fields.decode(String.self, forKey: .time)
        num = (try? fields.decode(Int.self, forKey: .num)) ?? (try? fields.decode(String.self, forKey: .num)).flatMap(Int.init)
        action = try? fields.decode(String.self, forKey: .action)
    }
}

private struct WireClaimedAward: Decodable {
    let createdAt: String?

    private enum CodingKeys: String, CodingKey { case createdAt }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        createdAt = try? fields.decode(String.self, forKey: .createdAt)
    }
}
