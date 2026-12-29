import Foundation

public struct SignalSearchImporter: Sendable {
    public enum State: Hashable, Sendable {
        case idle
        case validating
        case fetching(channel: SignalChannel, page: Int, importedCount: Int)
        case completed(Summary)
        case failed(ImportError)
    }

    public enum ImportError: LocalizedError, Hashable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
        case invalidURL
        case differentAccount(GameUID)
        case unsupportedServer
        case expiredAuthkey
        case rateLimited
        case emptyHistory
        case network
        case unexpectedResponse(retcode: Int?)

        public var errorDescription: String? { description }
        public var debugDescription: String { description }

        public var description: String {
            switch self {
            case .invalidURL:
                "This link isn't a valid Signal Search history URL."
            case .differentAccount:
                "This Signal Search link belongs to a different account."
            case .unsupportedServer:
                "This Signal Search link is not from a supported global server."
            case .expiredAuthkey:
                "This Signal Search link has expired. Open Signal Search history in-game and copy a fresh link."
            case .rateLimited:
                "HoYoVERSE rate-limited Signal Search history requests. Wait a moment and try again."
            case .emptyHistory:
                "No Signal Search pulls were returned for this account."
            case .network:
                "Couldn't reach HoYoVERSE Signal Search servers. Check your connection and try again."
            case .unexpectedResponse(let retcode):
                retcode.map { "Signal Search returned an unexpected response (code \($0))." }
                    ?? "Signal Search returned an unexpected response."
            }
        }
    }

    public struct Summary: Hashable, Sendable {
        public let uid: GameUID?
        public let importedAt: Date
        public let history: PullHistory
        public let added: [SignalChannel: Int]
        /// The pulls this read found that the archive did not have, oldest first.
        public let newRecords: [PullRecord]
        public let progress: Progress
        /// Leaves out a channel whose latest streak has a pull the archive saved with different details.
        public let pityEvidence: [SignalChannel: PityEvidence]

        /// Independent rerun channels present in a file but absent from the four-channel archive.
        public internal(set) var skippedReruns = 0
        /// Channels whose pagination stopped early (page limit or cursor cycle) while more pulls may remain.
        public internal(set) var truncatedChannels: Set<SignalChannel> = []

        public var addedCount: Int { added.values.reduce(0, +) }
    }

    /// One uninterrupted run of server records ending at the latest S-rank.
    public struct PityEvidence: Hashable, Codable, Sendable {
        let newest: PullID
        let sRank: PullID
        /// Older archives saved only the pull ID. A merge can retain a different item under that ID.
        let sRankItemID: Int?
        let pullsSinceS: Int
    }

    /// What a run has read so far: every row HoYo sent, including rows the archive already holds.
    public struct Progress: Hashable, Sendable {
        public private(set) var read = 0
        public private(set) var newest: Date?
        public private(set) var oldest: Date?

        public init() {}

        mutating func count(_ records: [PullRecord]) {
            guard !records.isEmpty else { return }
            read += records.count
            var maxRef = newest?.timeIntervalSinceReferenceDate ?? -Double.infinity
            var minRef = oldest?.timeIntervalSinceReferenceDate ?? Double.infinity
            for record in records {
                let t = record.timeReferenceInterval
                if t > maxRef { maxRef = t }
                if t < minRef { minRef = t }
            }
            newest = Date(timeIntervalSinceReferenceDate: maxRef)
            oldest = Date(timeIntervalSinceReferenceDate: minRef)
        }
    }

    /// HoYo serves Signal Search history for the last six months.
    public static let keptMonths = 6

    private static let calendars: [ServerRegion: Calendar] = {
        var map: [ServerRegion: Calendar] = [:]
        for region in ServerRegion.allCases {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = region.timeZone
            map[region] = calendar
        }
        return map
    }()

    public static func keptSince(_ now: Date, on region: ServerRegion) -> Date {
        (calendars[region] ?? Calendar(identifier: .gregorian))
            .date(byAdding: .month, value: -keptMonths, to: now) ?? now
    }

    public static let pageSize = 20
    public static let pageSpacing = Duration.milliseconds(400)

    private let session: URLSession
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void

    public init(session: URLSession, now: @escaping @Sendable () -> Date = Date.init,
                sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.session = session
        self.now = now
        self.sleep = sleep
    }

    /// `archiveSyncedAt` is when a server read of this account was last saved. Each channel stops at the pulls that read
    /// covered. Without it the archive may come from an incomplete file, so every channel is read to its end. A date
    /// ahead of the clock can't say which pulls were covered, so it counts as none.
    public func run(link text: String, archive: PullHistory = PullHistory(), archiveSyncedAt: Date? = nil,
                    selectedUID: GameUID? = nil,
                    onChange: @Sendable (State) -> Void = { _ in },
                    onProgress: @Sendable (Progress) -> Void = { _ in }) async -> State {
        let started = now()
        let syncedAt = archiveSyncedAt.flatMap { $0 <= started ? $0 : nil }
        var run = SignalImportRun(archive: archive, archiveSyncedAt: syncedAt)
        func apply(_ event: SignalImportRun.Event) {
            let read = run.progress
            run = run.applying(event)
            if run.progress != read { onProgress(run.progress) }
            onChange(run.state)
        }
        guard let link = SignalSearchLink(pasted: text) else {
            apply(.youPasteBadLink)
            return run.state
        }
        let configuration = session.configuration
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        let reader = URLSession(configuration: configuration)
        defer { reader.finishTasksAndInvalidate() }
        apply(.youPasteLink(link))
        var sentRequest = false
        while true {
            let channel: SignalChannel
            let request: URLRequest
            switch run.state {
            case .validating:
                channel = SignalChannel.importOrder[0]
                request = link.request(channel: channel, page: 1, size: 1, endID: nil)
            case .fetching(let current, let page, _):
                channel = current
                request = link.request(channel: current, page: page, size: Self.pageSize, endID: run.cursor)
            default:
                return run.state
            }
            if sentRequest {
                do { try await sleep(Self.pageSpacing) } catch {
                    apply(.youCancel)
                    continue
                }
            }
            sentRequest = true
            switch await fetch(request, channel: channel, region: link.region, using: reader) {
            case .cancelled: apply(.youCancel)
            case .refused(let error): apply(.serverRefused(error))
            case .page(let page):
                if let uid = page.uid, let selectedUID, uid != selectedUID {
                    apply(.serverRefused(.differentAccount(uid)))
                } else {
                    apply(run.state == .validating ? .linkAccepted(page.uid) : .pageArrived(page))
                }
            }
        }
    }

    private enum Outcome {
        case page(SignalLogPage)
        case refused(ImportError)
        case cancelled
    }

    private func fetch(_ request: URLRequest, channel: SignalChannel, region: ServerRegion,
                       using reader: URLSession) async -> Outcome {
        guard !Task.isCancelled else { return .cancelled }
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await reader.httpData(for: request)
        } catch let error as URLError where error.code == .cancelled {
            return .cancelled
        } catch is CancellationError {
            return .cancelled
        } catch {
            return .refused(.network)
        }
        if response.statusCode == 429 { return .refused(.rateLimited) }
        guard response.statusCode == 200,
              let wire = try? JSONDecoder().decode(WireResponse.self, from: data)
        else { return .refused(.unexpectedResponse(retcode: nil)) }
        switch wire.retcode {
        case 0: break
        // HoYo gacha log retcodes, as handled by lgou2w/HoYo.Gacha and seriaati/genshin.py.
        case -101: return .refused(.expiredAuthkey)
        case -110: return .refused(.rateLimited)
        case -100, -109: return .refused(.invalidURL)
        default: return .refused(.unexpectedResponse(retcode: wire.retcode))
        }
        guard let rows = wire.data?.list,
              let records = try? rows.map({ try $0.record(on: channel, region: region) })
        else { return .refused(.unexpectedResponse(retcode: wire.retcode)) }
        guard let first = rows.first else { return .page(SignalLogPage(uid: nil, records: [], receivedAt: now())) }
        let uid: GameUID
        switch GameUID.validateGlobal(first.uid) {
        case .success(let global):
            uid = global
        case .failure(.unsupportedServer):
            return .refused(.unsupportedServer)
        case .failure(.malformed):
            return .refused(.unexpectedResponse(retcode: 0))
        }
        guard uid.region == region, rows.allSatisfy({ $0.uid == uid.rawValue }) else {
            return .refused(.unexpectedResponse(retcode: 0))
        }
        return .page(SignalLogPage(uid: uid, records: records, receivedAt: now()))
    }
}

private struct WireResponse: Decodable {
    let retcode: Int
    let data: WireLogData?

    private enum CodingKeys: String, CodingKey { case retcode, data }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        retcode = try c.decode(Int.self, forKey: .retcode)
        data = retcode == 0 ? try c.decodeIfPresent(WireLogData.self, forKey: .data) : nil
    }
}

private struct WireLogData: Decodable {
    let list: [WireLogRow]

    private enum CodingKeys: CodingKey { case list }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        var rows = try container.nestedUnkeyedContainer(forKey: .list)
        var page: [WireLogRow] = []
        while !rows.isAtEnd {
            guard page.count < SignalSearchImporter.pageSize else {
                throw DecodingError.dataCorruptedError(in: rows, debugDescription: "Oversized Signal Search page")
            }
            page.append(try rows.decode(WireLogRow.self))
        }
        list = page
    }
}

private struct WireLogRow: Decodable {
    let uid: String
    let id: String
    let gachaType: String?
    let count: String?
    let itemID: String
    let name: String
    let rankType: String
    let time: String

    private enum CodingKeys: String, CodingKey {
        case uid, id, name, time, count
        case gachaType = "gacha_type"
        case itemID = "item_id"
        case rankType = "rank_type"
    }

    struct Malformed: Error {}

    func record(on channel: SignalChannel, region: ServerRegion) throws(Malformed) -> PullRecord {
        if let gachaType {
            guard let parsed = Int(gachaType),
                  parsed == channel.rawValue || parsed == channel.baseGachaType else { throw Malformed() }
        }
        guard count == nil || count == "" || count == "1",
              let pullID = PullID(id), pullID.rawValue > 0,
              let item = Int(itemID), let kind = PullItemKind(itemID: item),
              let rarity = Rarity(signalRankType: rankType),
              let instant = Self.instant(time, in: region),
              GameClock.supportedInstants.contains(instant)
        else { throw Malformed() }
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...100).contains(trimmedName.count) else { throw Malformed() }
        return PullRecord(id: pullID, channel: channel, itemID: item, name: trimmedName, kind: kind, rarity: rarity,
                          time: instant)
    }

    private static func instant(_ text: String, in region: ServerRegion) -> Date? {
        EventTime.WallClock(text)?.instant(atUTCOffset: region.utcOffsetSeconds)
    }
}

extension Rarity {
    /// ZZZ rank_type: 4 is S, 3 is A, 2 is B (seriaati/genshin.py SignalSearch).
    init?(signalRankType: String) {
        switch signalRankType {
        case "4": self = .s
        case "3": self = .a
        case "2": self = .b
        default: return nil
        }
    }
}
