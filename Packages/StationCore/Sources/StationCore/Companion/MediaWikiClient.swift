import Foundation

struct WikiArticle: Sendable {
    let title: String
    let markup: String
}

struct MediaWikiClient: Sendable {
    static let apiURL = URL(string: "https://zenless-zone-zero.fandom.com/api.php")!
    static let maxCategoryPages = 20
    static let maxConsecutiveEmptyCategoryPages = 2

    let session: URLSession
    let apiURL: URL
    let retryPolicy: CompanionRetryPolicy

    init(session: URLSession, apiURL: URL, retryPolicy: CompanionRetryPolicy = .default) {
        self.session = session
        self.apiURL = apiURL
        self.retryPolicy = retryPolicy
    }

    func article(_ title: String) async throws -> WikiArticle? {
        try await revisions(for: title)?.pages?.values.first?.article
    }

    func articles(_ titles: [String]) async throws -> [String: WikiArticle] {
        var articles: [String: WikiArticle] = [:]
        for start in stride(from: 0, to: titles.count, by: 50) {
            let batch = titles[start..<min(start + 50, titles.count)]
            guard let query = try await revisions(for: batch.joined(separator: "|")) else {
                throw CatalogError.malformed
            }
            let pages = Dictionary((query.pages?.values.compactMap(\.article) ?? []).map {
                (Self.titleKey($0.title), $0)
            }, uniquingKeysWith: { first, _ in first })
            let redirects = Dictionary((query.redirects ?? []).map {
                (Self.titleKey($0.from), Self.titleKey($0.to))
            }, uniquingKeysWith: { first, _ in first })
            for title in batch {
                var key = Self.titleKey(title)
                var seen: Set<String> = []
                while let next = redirects[key], seen.insert(key).inserted {
                    key = next
                }
                articles[title] = pages[key]
            }
        }
        return articles
    }

    private func revisions(for titles: String) async throws -> Response.Query? {
        let response = try await query([
            .init(name: "titles", value: titles.replacingOccurrences(of: " ", with: "_")),
            .init(name: "prop", value: "revisions"),
            .init(name: "rvprop", value: "content"),
            .init(name: "redirects", value: "1"),
        ])
        return response.query
    }

    private static func titleKey(_ title: String) -> String {
        title.replacingOccurrences(of: "_", with: " ").lowercased()
    }

    func imageURL(_ file: String?) async throws -> URL? {
        guard var title = file?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        if let galleryTitle = Self.firstGalleryEntry(in: title) {
            title = galleryTitle
        }
        title = title.replacingOccurrences(of: "[[", with: "").replacingOccurrences(of: "]]", with: "")
            .split(separator: "|", maxSplits: 1).first?.replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !title.isEmpty else { return nil }
        let response = try await query([
            .init(name: "titles", value: title.lowercased().hasPrefix("file:") ? title : "File:" + title),
            .init(name: "prop", value: "imageinfo"),
            .init(name: "iiprop", value: "url"),
        ])
        return response.query?.pages?.values.first?.imageinfo?.first?.url.flatMap(CompanionURL.https)
    }

    private static func firstGalleryEntry(in text: String) -> String? {
        guard let open = text.firstMatch(of: /(?i)^<gallery(?:(?:\s|\/)[^>]*)?>/) else { return nil }
        if text[open.range].dropLast().last == "/" { return "" }
        let afterOpen = open.range.upperBound
        let body: Substring
        if let close = text[afterOpen...].firstMatch(of: /(?i)<\/gallery\s*>/) {
            body = text[afterOpen..<close.range.lowerBound]
        } else {
            body = text[afterOpen...]
        }
        return body.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first(where: { !$0.isEmpty }) ?? ""
    }

    func categoryMembers(_ category: String, limit: Int, newestFirst: Bool = false) async throws -> [String] {
        guard limit > 0 else { return [] }
        let title = category.hasPrefix("Category:") ? category : "Category:" + category
        var seenCursors: Set<String> = []
        var continuation: [String: String] = [:]
        var titles: [String] = []
        var pages = 0
        var consecutiveEmptyPages = 0
        repeat {
            pages += 1
            let response = try await query([
                .init(name: "list", value: "categorymembers"),
                .init(name: "cmtitle", value: title.replacingOccurrences(of: " ", with: "_")),
                .init(name: "cmsort", value: "sortkey"),
                .init(name: "cmdir", value: newestFirst ? "desc" : "asc"),
                .init(name: "cmlimit", value: String(min(500, limit - titles.count))),
            ] + continuation.keys.sorted().map { URLQueryItem(name: $0, value: continuation[$0]) })
            guard let members = response.query?.categorymembers else { throw CatalogError.malformed }
            if members.isEmpty {
                consecutiveEmptyPages += 1
            } else {
                consecutiveEmptyPages = 0
                titles += members.map(\.title)
            }
            continuation = response.continuation ?? [:]
        } while titles.count < limit
            && pages < Self.maxCategoryPages
            && consecutiveEmptyPages < Self.maxConsecutiveEmptyCategoryPages
            && continuation["cmcontinue"].map({ !$0.isEmpty && seenCursors.insert($0).inserted }) == true
        return Array(titles.prefix(limit))
    }

    func expand(_ markup: String) async throws -> String {
        let response = try await request(action: "expandtemplates", parameters: [
            .init(name: "text", value: markup), .init(name: "prop", value: "wikitext"),
        ])
        guard let expanded = response.expandtemplates?.markup else { throw CatalogError.malformed }
        return expanded
    }

    private func query(_ parameters: [URLQueryItem]) async throws -> Response {
        try await request(action: "query", parameters: parameters)
    }

    private func request(action: String, parameters: [URLQueryItem]) async throws -> Response {
        guard var components = URLComponents(url: apiURL, resolvingAgainstBaseURL: false) else {
            throw CatalogError.malformed
        }
        components.queryItems = [.init(name: "action", value: action), .init(name: "format", value: "json")] + parameters
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
            .replacingOccurrences(of: "/", with: "%2F")
        guard let url = components.url else { throw CatalogError.malformed }
        var request = URLRequest(url: url)
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("StationCore/1.0 (Zenless Zone Zero public data client)", forHTTPHeaderField: "User-Agent")
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await CompanionHTTP.data(for: request, session: session, retryPolicy: retryPolicy)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError {
            if error.code == .cancelled || Task.isCancelled {
                throw CancellationError()
            }
            StationLog.record(.network(.catalogRequestFailed))
            throw error.meansOffline ? CatalogError.offline : CatalogError.transport(error.code)
        } catch {
            if Task.isCancelled { throw CancellationError() }
            StationLog.record(.network(.catalogRequestFailed))
            throw CatalogError.transport(.unknown)
        }
        guard (200..<300).contains(response.statusCode) else {
            StationLog.record(.network(.catalogRequestFailed))
            throw CatalogError.httpStatus(response.statusCode)
        }
        guard !CompanionMediaValidator.isHTMLContentType(response),
              let decoded = try? JSONDecoder().decode(Response.self, from: data), decoded.error == nil else {
            throw CatalogError.malformed
        }
        return decoded
    }

    private struct Response: Decodable {
        struct APIError: Decodable { let code: String }
        struct Query: Decodable {
            let pages: Pages?
            let categorymembers: [Member]?
            let redirects: [Redirect]?
        }
        struct Redirect: Decodable {
            let from: String
            let to: String
        }
        struct Member: Decodable { let title: String }
        struct ImageInfo: Decodable { let url: String? }
        struct Page: Decodable {
            let title: String
            let revisions: [Revision]?
            let imageinfo: [ImageInfo]?

            var article: WikiArticle? {
                guard let markup = revisions?.first?.markup, !markup.isEmpty else { return nil }
                return WikiArticle(title: title, markup: markup)
            }
        }
        struct Pages: Decodable {
            let values: [Page]

            init(from decoder: any Decoder) throws {
                let container = try decoder.singleValueContainer()
                if let pages = try? container.decode([Page].self) {
                    values = pages
                } else {
                    values = Array(try container.decode([String: Page].self).values)
                }
            }
        }
        struct Expanded: Decodable {
            let wikitext: String?
            let legacy: String?
            let content: String?

            var markup: String? { wikitext ?? content ?? legacy }

            enum CodingKeys: String, CodingKey {
                case wikitext, content
                case legacy = "*"
            }
        }
        struct Revision: Decodable {
            let content: Expanded
            let slots: [String: Expanded]?

            var markup: String? { slots?["main"]?.markup ?? content.markup }

            enum CodingKeys: String, CodingKey { case slots }

            init(from decoder: any Decoder) throws {
                content = try Expanded(from: decoder)
                let container = try decoder.container(keyedBy: CodingKeys.self)
                slots = try container.decodeIfPresent([String: Expanded].self, forKey: .slots)
            }
        }

        let query: Query?
        let continuation: [String: String]?
        let expandtemplates: Expanded?
        let error: APIError?

        enum CodingKeys: String, CodingKey {
            case query, expandtemplates, error
            case continuation = "continue"
        }
    }
}

enum CompanionURL {
    static func https(_ url: URL) -> URL? {
        if url.baseURL == nil {
            let abs = url.absoluteString
            if let fast = abs.utf8.withContiguousStorageIfAvailable({ buf -> Bool in
                guard let ptr = buf.baseAddress else { return false }
                let n = buf.count
                guard n >= 9,
                      (ptr[0] | 0x20) == 0x68, (ptr[1] | 0x20) == 0x74,
                      (ptr[2] | 0x20) == 0x74, (ptr[3] | 0x20) == 0x70,
                      (ptr[4] | 0x20) == 0x73,
                      ptr[5] == 0x3A, ptr[6] == 0x2F, ptr[7] == 0x2F else { return false }
                var i = 8
                var hasAlnum = false
                while i < n {
                    let b = ptr[i]
                    if b == 0x2F || b == 0x3F || b == 0x23 { break }
                    if (b >= 0x61 && b <= 0x7A) || (b >= 0x41 && b <= 0x5A) || (b >= 0x30 && b <= 0x39) {
                        hasAlnum = true
                    } else if b != 0x2E && b != 0x2D {
                        return false
                    }
                    i &+= 1
                }
                return hasAlnum
            }), fast {
                return url
            }
        }
        guard url.scheme?.lowercased() == "https", url.host() != nil, url.user == nil, url.password == nil else {
            return nil
        }
        return url
    }

    static func https(_ text: String) -> URL? {
        URL(string: text).flatMap(https)
    }
}

extension CatalogAgent {
    public func mindscapeURL(session: URLSession = .shared) async throws -> URL? {
        let wiki = MediaWikiClient(session: session, apiURL: MediaWikiClient.apiURL)
        if let image = try await wiki.imageURL("Mindscape \(fullName) Full.png") { return image }
        guard name != fullName else { return nil }
        return try await wiki.imageURL("Mindscape \(name) Full.png")
    }
}
