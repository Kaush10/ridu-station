import Foundation

public struct InterKnotTicket: Hashable, Codable, Sendable {
    public let year: Int
    public let month: Int
    public let fileTitle: String
    public let imageURL: URL
}

public struct InterKnotMediaClient: Sendable {
    private let wiki: MediaWikiClient
    private let cache: CompanionCache<InterKnotTicket>
    private let cutouts: InterKnotTicketCutoutCache
    private let preprocessedCutoutBaseURL: URL?
    private let now: @Sendable () -> Date

    public init(cacheDirectory: URL = .cachesDirectory.appending(path: "StationCore", directoryHint: .isDirectory),
                session: URLSession = .shared,
                apiURL: URL = URL(string: "https://zenless-zone-zero.fandom.com/api.php")!,
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.init(cacheDirectory: cacheDirectory, session: session, apiURL: apiURL,
                  preprocessedCutoutBaseURL: nil, now: now)
    }

    public init(cacheDirectory: URL = .cachesDirectory.appending(path: "StationCore", directoryHint: .isDirectory),
                session: URLSession = .shared, apiURL: URL = URL(string: "https://zenless-zone-zero.fandom.com/api.php")!,
                preprocessedCutoutBaseURL: URL?, now: @escaping @Sendable () -> Date = { Date() }) {
        wiki = MediaWikiClient(session: session, apiURL: apiURL)
        cache = CompanionCache(directory: cacheDirectory, namespace: "inter-knot-ticket-v1", freshFor: 86_400, now: now)
        cutouts = InterKnotTicketCutoutCache(directory: cacheDirectory)
        self.preprocessedCutoutBaseURL = preprocessedCutoutBaseURL.flatMap(CompanionURL.https)
        self.now = now
    }

    /// Returns the selected sidecar's transparent cutout or nil when no usable art is available.
    public func cutout(at date: Date? = nil, clock: GameClock) async -> Data? {
        let ticket = InterKnotTicketCatalog.ticket(at: date ?? now(), clock: clock)
        return await cutouts.data(for: ticket) {
            if let base = preprocessedCutoutBaseURL, let data = await download(base.appending(path: ticket.stem + ".png")) {
                if InterKnotTicketCutoutProcessor.matchesCutout(data, for: ticket) { return data }
                StationLog.record(.media(.ticketCutoutInvalid))
            }
            if let processed = await downloadOriginal(ticket.sourceImage, for: ticket) {
                return processed
            }
            let file = "Inter-Knot_Membership_" + ticket.sourceFile
            guard let fallback = try? await wiki.imageURL(file) else {
                if !Task.isCancelled { StationLog.record(.media(.ticketLookupFailed)) }
                return nil
            }
            return await downloadOriginal(fallback, for: ticket)
        }
    }

    /// The requested month uses UTC. A stale ticket for that month can return while a refresh runs.
    public func ticket(at date: Date? = nil) async throws -> InterKnotTicket {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let components = calendar.dateComponents([.year, .month], from: date ?? now())
        guard let year = components.year, let month = components.month, (1...12).contains(month) else {
            throw CatalogError.malformed
        }
        calendar.locale = Locale(identifier: "en_US_POSIX")
        let names = calendar.monthSymbols
        let monthName = names[month - 1]
        let prefix = "File:Inter-Knot Membership Ticket \(monthName)"
        return try await cache.value(for: "\(wiki.apiURL.absoluteString)|\(year)-\(month)", staleWhileRevalidate: true) {
            for title in ["\(prefix) \(year).png", "\(prefix).png"] {
                if let url = try await wiki.imageURL(title) {
                    return InterKnotTicket(year: year, month: month, fileTitle: title, imageURL: url)
                }
            }
            throw CatalogError.malformed
        }
    }

    private func downloadOriginal(_ url: URL, for ticket: InterKnotTicketCatalog.Ticket) async -> Data? {
        let original = url.appending(queryItems: [.init(name: "format", value: "original")])
        guard let data = await download(original) else { return nil }
        guard let cutout = InterKnotTicketCutoutProcessor.process(data, for: ticket) else {
            StationLog.record(.media(.ticketCutoutFailed))
            return nil
        }
        return cutout
    }

    private func download(_ url: URL) async -> Data? {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.httpShouldHandleCookies = false
        request.setValue("image/png", forHTTPHeaderField: "Accept")
        request.setValue("StationCore/1.0 (Zenless Zone Zero public data client)", forHTTPHeaderField: "User-Agent")
        do {
            return try await CatalogHTTP.get(request, session: wiki.session)
        } catch {
            if !Task.isCancelled, error != .transport(.cancelled) {
                StationLog.record(.media(.ticketDownloadFailed))
            }
            return nil
        }
    }
}

private actor InterKnotTicketCutoutCache {
    private let directory: URL
    private var pending: [String: Task<Data?, Never>] = [:]

    init(directory: URL) {
        self.directory = directory.appending(path: "InterKnotTickets/v1", directoryHint: .isDirectory)
    }

    func data(for ticket: InterKnotTicketCatalog.Ticket, load: @Sendable @escaping () async -> Data?) async -> Data? {
        let stem = ticket.stem
        if let task = pending[stem] { return await task.value }
        let url = directory.appending(path: stem + ".png")
        if let cached = try? Data(contentsOf: url), InterKnotTicketCutoutProcessor.matchesCutout(cached, for: ticket) {
            return cached
        }
        let task = Task<Data?, Never> {
            guard let data = await load() else { return nil }
            try? StoreFiles.createFolder(directory)
            try? StoreFiles.write(data, to: url)
            return data
        }
        pending[stem] = task
        defer { pending[stem] = nil }
        return await task.value
    }
}
