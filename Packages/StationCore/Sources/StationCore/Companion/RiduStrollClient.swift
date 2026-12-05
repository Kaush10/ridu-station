import Foundation

public struct RiduStrollSticker: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let imageURL: URL
    public let sort: Int
}

public struct RiduStrollPack: Hashable, Codable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let iconURL: URL?
    public let stickers: [RiduStrollSticker]
}

public struct RiduStrollCatalog: Hashable, Codable, Sendable {
    public let packs: [RiduStrollPack]

    public func pack(id: String) -> RiduStrollPack? { packs.first { $0.id == id } }

    public func sticker(id: String) -> RiduStrollSticker? {
        packs.lazy.compactMap { $0.stickers.first { $0.id == id } }.first
    }

    /// HoYoLAB publishes sticker IDs without character labels. Associations come from a reviewed ID mapping.
    public func stickers(for character: AgentID, associations: [AgentID: Set<String>]) -> [RiduStrollSticker] {
        guard let ids = associations[character] else { return [] }
        return packs.flatMap(\.stickers).filter { ids.contains($0.id) }
    }
}

public struct RiduStrollClient: Sendable {
    public static let catalogURL = URL(string: "https://bbs-api-os.hoyolab.com/community/pendant/wapi/pendant/list")!

    private let session: URLSession
    private let url: URL
    private let cache: CompanionCache<RiduStrollCatalog>

    public init(cacheDirectory: URL, session: URLSession = .shared, url: URL = catalogURL,
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.session = session
        self.url = url
        cache = CompanionCache(directory: cacheDirectory, namespace: "ridu-stroll-v1", freshFor: 86_400, now: now)
    }

    public func catalog() async throws -> RiduStrollCatalog {
        try await cache.value(for: url.absoluteString) {
            var packs: [RiduStrollPack] = []
            var seenPacks: Set<String> = []
            var seenCursors: Set<String> = []
            var cursor: String?
            repeat {
                let page = try await page(after: cursor)
                packs += page.list.compactMap(\.pack).filter { seenPacks.insert($0.id).inserted }
                if page.isLast {
                    guard !packs.isEmpty else { throw CatalogError.malformed }
                    return RiduStrollCatalog(packs: packs)
                }
                guard seenCursors.count < 100, seenCursors.insert(page.lastID).inserted else { throw CatalogError.malformed }
                cursor = page.lastID
            } while true
        }
    }

    private func page(after cursor: String?) async throws -> WirePage {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw CatalogError.malformed
        }
        components.queryItems = (components.queryItems ?? []) + [
            .init(name: "type", value: "3"), .init(name: "gids", value: "8"), .init(name: "page_size", value: "100"),
        ] + (cursor.map { [URLQueryItem(name: "last_id", value: $0)] } ?? [])
        guard let endpoint = components.url else { throw CatalogError.malformed }
        var request = URLRequest(url: endpoint)
        request.httpShouldHandleCookies = false
        request.setValue("en-us", forHTTPHeaderField: "x-rpc-language")
        let data = try await CatalogHTTP.get(request, session: session)
        guard let response = try? JSONDecoder().decode(WireResponse.self, from: data),
              response.retcode == 0, let page = response.data
        else { throw CatalogError.malformed }
        return page
    }

    private struct WireResponse: Decodable {
        let retcode: Int
        let data: WirePage?
    }

    private struct WirePage: Decodable {
        let list: [Pack]
        let isLast: Bool
        let lastID: String

        enum CodingKeys: String, CodingKey {
            case list
            case isLast = "is_last"
            case lastID = "last_id"
        }
    }

    private struct Pack: Decodable {
        let id: String
        let title: String
        let url: String?
        let details: [Sticker]?

        var pack: RiduStrollPack? {
            guard title.localizedCaseInsensitiveContains("Ridu Stroll"), !id.isEmpty else { return nil }
            var seenIDs: Set<String> = []
            let stickers = (details ?? []).compactMap(\.sticker).filter { seenIDs.insert($0.id).inserted }
                .sorted { $0.sort < $1.sort }
            guard !stickers.isEmpty else { return nil }
            return RiduStrollPack(id: id, title: title, iconURL: url.flatMap(CompanionURL.https), stickers: stickers)
        }
    }

    private struct Sticker: Decodable {
        let id: String
        let url: String
        let sort: Int

        var sticker: RiduStrollSticker? {
            guard !id.isEmpty, let imageURL = CompanionURL.https(url) else { return nil }
            var original = URLComponents(url: imageURL, resolvingAgainstBaseURL: false)
            if imageURL.host() == "upload-os-bbs.hoyolab.com", imageURL.pathExtension.lowercased() == "png" {
                let kept = original?.queryItems?.filter { $0.name != "x-oss-process" }
                original?.queryItems = kept?.isEmpty == false ? kept : nil
            }
            return RiduStrollSticker(id: id, imageURL: original?.url ?? imageURL, sort: sort)
        }
    }
}
