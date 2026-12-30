import Foundation

struct HoYoWikiArtwork: Sendable {
    private struct Envelope<Payload: Decodable>: Decodable {
        let retcode: Int
        let data: Payload?
    }

    private struct EngineList: Decodable {
        struct Entry: Decodable {
            let entryPageId: String
            let name: String
        }
        let list: [Entry]
        let total: Int

        private enum CodingKeys: CodingKey { case list, total }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            list = try values.decode([Entry].self, forKey: .list)
            // The live list encodes its count as text. Also accept a JSON number.
            if let text = try? values.decode(String.self, forKey: .total), let count = Int(text) {
                total = count
            } else {
                total = try values.decode(Int.self, forKey: .total)
            }
        }
    }

    private struct EnginePage: Decodable {
        struct Module: Decodable {
            struct Component: Decodable {
                let componentId: String
                let data: String
            }
            let components: [Component]
        }

        struct Page: Decodable {
            let modules: [Module]
        }

        let page: Page
    }

    private struct Gallery: Decodable {
        struct Item: Decodable {
            let key: String
            let img: String
        }
        let list: [Item]
    }

    private struct Disc: Codable, Sendable {
        let url: URL?
    }

    private static let api = URL(string: "https://sg-wiki-api-static.hoyolab.com/hoyowiki/zzz/wapi")!
    private let session: URLSession
    private let retryPolicy: CompanionRetryPolicy
    private let engines: CompanionCache<[String: String]>
    private let discs: CompanionCache<Disc>
    private let media: CompanionCache<CodexArtwork.Asset>

    init(session: URLSession, directory: URL,
         retryPolicy: CompanionRetryPolicy = .default,
         negativeCacheTTL: TimeInterval = CompanionCacheLimits.defaultNegativeCacheTTL,
         now: @escaping @Sendable () -> Date = { Date() }) {
        self.session = session
        self.retryPolicy = retryPolicy
        engines = CompanionCache(directory: directory, namespace: "hoyowiki-engine-list", freshFor: 86_400,
                                 negativeCacheTTL: negativeCacheTTL, now: now)
        discs = CompanionCache(directory: directory, namespace: "hoyowiki-engine-discs", freshFor: 7 * 86_400,
                               negativeCacheTTL: negativeCacheTTL, now: now)
        media = CompanionCache(directory: directory, namespace: "hoyowiki-media", freshFor: 30 * 86_400,
                               maxMemoryEntries: 8, maxDiskBytes: CompanionCacheLimits.mediaMaxDiskBytes,
                               negativeCacheTTL: negativeCacheTTL, now: now)
    }

    static func isCDN(_ url: URL) -> Bool {
        guard let host = CompanionURL.https(url)?.host()?.lowercased() else { return false }
        return host == "act-upload.hoyoverse.com" || host == "act-webstatic.hoyoverse.com"
    }

    func interfaceAnimation(named name: String) async throws -> URL? {
        try Task.checkCancellation()
        let entries = try await engines.value(for: "en-us", staleWhileRevalidate: true) { try await loadEngines() }
        try Task.checkCancellation()
        guard let id = entries[name], !id.isEmpty, id.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        // Yesterday Calls and Grill O'Wisp label the inventory turntable as the interface.
        // Keep their Japanese equipment art separate from previously cached turntables.
        let useJapanese = id == "964" || id == "936"
        let disc = try await discs.value(for: useJapanese ? "ja-jp-\(id)" : id, staleWhileRevalidate: true) {
            var malformed = false
            if !useJapanese,
               let url = try await gallery(id, language: "en-us", label: "Interface Animation", malformed: &malformed) {
                return Disc(url: url)
            }
            // The same entry IDs have more complete equipment art in other languages.
            // The inventory turntable and the agent effects are different animations.
            let (language, label) = id == "3" ? ("ko-kr", "클로즈업 시연 2") : ("ja-jp", "装備画面")
            let url = try await gallery(id, language: language, label: label, malformed: &malformed)
            if url == nil && malformed { throw CompanionAssetError.invalidPayload }
            return Disc(url: url)
        }
        try Task.checkCancellation()
        return disc.url
    }

    private func gallery(_ id: String, language: String, label: String, malformed: inout Bool) async throws -> URL? {
        guard var url = URLComponents(url: Self.api.appending(path: "entry_page"), resolvingAgainstBaseURL: false) else {
            throw URLError(.badURL)
        }
        url.queryItems = [URLQueryItem(name: "entry_page_id", value: id)]
        guard let requestURL = url.url else { throw URLError(.badURL) }
        let page: EnginePage = try await fetch(URLRequest(url: requestURL), language: language)
        let components = page.page.modules.flatMap(\.components)
        for component in components where component.componentId == "gallery_character" {
            guard let gallery = try? JSONDecoder().decode(Gallery.self, from: Data(component.data.utf8)) else {
                malformed = true
                continue
            }
            for item in gallery.list where item.key.localizedCaseInsensitiveContains(label) {
                guard let asset = URL(string: item.img.trimmingCharacters(in: .whitespacesAndNewlines)),
                      Self.isCDN(asset) else { continue }
                return asset
            }
        }
        return nil
    }

    private func loadEngines() async throws -> [String: String] {
        var entries: [String: String] = [:]
        let size = 50
        for page in 1...20 {
            try Task.checkCancellation()
            var request = URLRequest(url: Self.api.appending(path: "get_entry_page_list"))
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data("""
                {"filters":[],"menu_id":"11","page_num":\(page),"page_size":\(size),"use_es":true}
                """.utf8)
            let result: EngineList = try await fetch(request)
            for row in result.list { entries[row.name] = row.entryPageId }
            if page * size >= result.total {
                guard !entries.isEmpty else { throw URLError(.cannotDecodeContentData) }
                return entries
            }
            guard result.list.count == size else { break }
        }
        throw URLError(.cannotDecodeContentData)
    }

    func loadAsset(_ url: URL, maxBytes: Int = CompanionMediaValidator.defaultMaxAssetBytes) async throws -> CodexArtwork.Asset {
        guard Self.isCDN(url) else { throw URLError(.unsupportedURL) }
        let session = session
        let retryPolicy = retryPolicy
        let asset = try await media.value(for: url.absoluteString, staleWhileRevalidate: true) {
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
            request.httpShouldHandleCookies = false
            let (bytes, response) = try await CompanionHTTP.data(for: request, session: session, retryPolicy: retryPolicy,
                                                                  accepts: Self.isCDN)
            let format = try CompanionMediaValidator.validateImage(bytes: bytes, response: response, maxBytes: maxBytes)
            return CodexArtwork.Asset(url: url, bytes: bytes, format: format)
        }
        try Task.checkCancellation()
        return asset
    }

    func purgeMemoryCache() async {
        await engines.purgeMemoryCache()
        await discs.purgeMemoryCache()
        await media.purgeMemoryCache()
    }

    func diskUsageBytes() async -> Int {
        await engines.diskUsageBytes() + discs.diskUsageBytes() + media.diskUsageBytes()
    }

    private func fetch<Payload: Decodable>(_ input: URLRequest, language: String = "en-us") async throws -> Payload {
        var request = input
        request.httpShouldHandleCookies = false
        request.setValue(language, forHTTPHeaderField: "x-rpc-language")
        request.setValue("zzz", forHTTPHeaderField: "x-rpc-wiki_app")
        request.setValue("https://wiki.hoyolab.com", forHTTPHeaderField: "Origin")
        request.setValue("https://wiki.hoyolab.com", forHTTPHeaderField: "Referer")
        let (data, response) = try await CompanionHTTP.data(for: request, session: session, retryPolicy: retryPolicy) {
            CompanionURL.https($0)?.host()?.lowercased() == Self.api.host()
        }
        try Task.checkCancellation()
        guard (200..<300).contains(response.statusCode) else {
            throw CompanionAssetError.httpStatus(response.statusCode)
        }
        guard !CompanionMediaValidator.isHTMLContentType(response) else {
            throw CompanionAssetError.invalidContentType(CompanionMediaValidator.mediaType(of: response) ?? "text/html")
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let envelope = try decoder.decode(Envelope<Payload>.self, from: data)
        guard envelope.retcode == 0, let payload = envelope.data else { throw URLError(.cannotDecodeContentData) }
        return payload
    }
}
