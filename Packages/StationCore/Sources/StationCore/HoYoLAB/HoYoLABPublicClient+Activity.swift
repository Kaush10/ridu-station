import Foundation

public struct HoYoLABActivityRead: Sendable {
    public let backfill: PlayActivityBackfill?
    public let globalFailure: HoYoLABError?
}

extension HoYoLABPublicClient {
    private static let historyUTCOffset = 8 * 3600

    public func activityBackfill(for role: GameRole, includeCheckInHistory: Bool = true) async -> PlayActivityBackfill? {
        await readActivityHistory(for: role, includeCheckInHistory: includeCheckInHistory).backfill
    }

    public func readActivityHistory(for role: GameRole, includeCheckInHistory: Bool) async -> HoYoLABActivityRead {
        let readAt = now()
        var failure: HoYoLABError?
        let months: [PolychromeLedger.MonthID]
        do throws(HoYoLABError) {
            months = try await readHistory(.ledgerMonth, query: ledgerQuery(for: role)) { envelope throws(HoYoLABError) in
                let months = try envelope.payload(WireLedgerMonths.self).months
                guard !months.isEmpty else { throw .decodeError }
                return months
            }
        } catch {
            if error.isGlobalFailure { return HoYoLABActivityRead(backfill: nil, globalFailure: error) }
            if error == .cancelled { return HoYoLABActivityRead(backfill: nil, globalFailure: nil) }
            months = []
            failure = error
        }
        var income: [WireLedgerIncome] = []
        var awards: [WireClaimedAward] = []
        var exhausted = true
        for month in months {
            do throws(HoYoLABError) {
                let done = try await appendHistory(to: &income, from: .ledgerDetail, query: ledgerQuery(for: role, month: month),
                                                   pageSize: 20, pageLimit: 30, currency: "PolychromesData", month: month)
                if !done { exhausted = false }
            } catch {
                failure = error
                if error.isGlobalFailure || error == .cancelled { break }
            }
        }
        if includeCheckInHistory, failure != .cancelled, failure?.isGlobalFailure != true {
            do throws(HoYoLABError) {
                let done = try await appendHistory(to: &awards, from: .checkInHistory, query: Self.checkInQuery,
                                                   pageSize: 10, pageLimit: 12)
                if !done { exhausted = false }
            } catch {
                failure = error
            }
        }
        guard failure != .cancelled, !Task.isCancelled else {
            return HoYoLABActivityRead(backfill: nil, globalFailure: nil)
        }
        let clock = role.region.clock
        let start = months.last.flatMap { GameDay(year: $0.year, month: $0.month, day: 1) }.map { day in
            Date(timeIntervalSince1970: Double(day.index * 86_400 - Self.historyUTCOffset))
        } ?? clock.start(of: clock.day(containing: readAt).adding(days: -90))
        let days = Self.activityDays(income: income, awards: awards, clock: clock, from: start, through: readAt)
        let completedVersion = failure == nil && exhausted ? PlayActivityBackfill.version : nil
        StationDiagnostics.network.info("Activity backfill months=\(months.count) income=\(income.count) awards=\(awards.count) backfilledDays=\(days.count) complete=\(completedVersion != nil)")
        let backfill = PlayActivityBackfill(days: days, completedVersion: completedVersion)
        return HoYoLABActivityRead(backfill: backfill, globalFailure: failure.flatMap { $0.isGlobalFailure ? $0 : nil })
    }

    private func readHistory<Value>(
        _ endpoint: HoYoLABEndpoint.Action, query: [URLQueryItem],
        decode: (HoYoLABEnvelope) throws(HoYoLABError) -> Value
    ) async throws(HoYoLABError) -> Value {
        var retcode: Int?
        do {
            let envelope = try await transport.perform(endpoint, query: query)
            retcode = envelope.retcode
            return try decode(envelope)
        } catch {
            let code = retcode.map(String.init) ?? "none"
            StationDiagnostics.network.error("Activity backfill \(String(describing: endpoint), privacy: .public) retcode=\(code, privacy: .public) error=\(String(describing: error), privacy: .public)")
            throw error
        }
    }

    private func appendHistory<Item: Decodable>(
        to items: inout [Item], from endpoint: HoYoLABEndpoint.Action, query: [URLQueryItem],
        pageSize: Int, pageLimit: Int, currency: String? = nil, month: PolychromeLedger.MonthID? = nil
    ) async throws(HoYoLABError) -> Bool {
        var query = query
        if let currency {
            query.append(URLQueryItem(name: "type", value: currency))
            query.append(URLQueryItem(name: "page_size", value: String(pageSize)))
        }
        var rowsRead = 0
        for page in 1...pageLimit {
            let pageQuery = query + [URLQueryItem(name: "current_page", value: String(page))]
            let wire = try await readHistory(endpoint, query: pageQuery) { envelope throws(HoYoLABError) in
                let wire = try envelope.nullablePayload(WireHistoryPage<Item>.self)
                guard wire?.currentPage == nil || wire?.currentPage == page,
                      currency == nil || wire?.dataType == nil || wire?.dataType == currency,
                      month == nil || wire?.dataMonth == nil || wire?.dataMonth == month?.wireValue else { throw .decodeError }
                return wire
            }
            guard let wire else { return true }
            let batch = wire.list ?? []
            rowsRead += batch.count
            items += batch.compactMap { $0 }
            let hasMore = wire.hasMore ?? wire.total.map { rowsRead < $0 } ?? (batch.count >= pageSize)
            if !hasMore { return true }
        }
        return false
    }

    private static func activityDays(
        income: [WireLedgerIncome], awards: [WireClaimedAward], clock: GameClock, from start: Date, through end: Date
    ) -> [GameDay: PlayActivityBackfill.Day] {
        func eligibleDay(_ text: String?) -> GameDay? {
            guard let text, let instant = historyInstant(text), start <= instant, instant <= end else { return nil }
            return clock.day(containing: instant)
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
        if let seconds = Int64(text) { return Date(timeIntervalSince1970: TimeInterval(seconds)) }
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
    let dataMonth: String?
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
