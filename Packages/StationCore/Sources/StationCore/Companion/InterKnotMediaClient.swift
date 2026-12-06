import Foundation

public struct InterKnotTicket: Hashable, Codable, Sendable {
    public let year: Int
    public let month: Int
    public let fileTitle: String
    public let imageURL: URL
}

// style: allow-unwired(GAR-20, expires: 2027-01-05)
public struct InterKnotMediaClient: Sendable {
    private let wiki: MediaWikiClient
    private let cache: CompanionCache<InterKnotTicket>
    private let now: @Sendable () -> Date

    public init(cacheDirectory: URL, session: URLSession = .shared,
                apiURL: URL = URL(string: "https://zenless-zone-zero.fandom.com/api.php")!,
                now: @escaping @Sendable () -> Date = { Date() }) {
        wiki = MediaWikiClient(session: session, apiURL: apiURL)
        cache = CompanionCache(directory: cacheDirectory, namespace: "inter-knot-ticket-v1", freshFor: 86_400, now: now)
        self.now = now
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
}
