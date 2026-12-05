import Foundation

struct WikiArticle: Sendable {
    let title: String
    let markup: String
}

struct MediaWikiClient: Sendable {
    static let apiURL = URL(string: "https://zenless-zone-zero.fandom.com/api.php")!

    let session: URLSession
    let apiURL: URL

    func article(_ title: String) async throws -> WikiArticle? {
        let response = try await query([
            .init(name: "titles", value: title.replacingOccurrences(of: " ", with: "_")),
            .init(name: "prop", value: "revisions"),
            .init(name: "rvprop", value: "content"),
            .init(name: "redirects", value: "1"),
        ])
        guard let page = response.query?.pages?.values.first,
              let markup = page.revisions?.first?.markup, !markup.isEmpty
        else { return nil }
        return WikiArticle(title: page.title, markup: markup)
    }

    func imageURL(_ file: String?) async throws -> URL? {
        guard var title = file?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        if title.hasPrefix("<gallery") {
            title = title.split(whereSeparator: \.isNewline).dropFirst().first.map(String.init) ?? ""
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

    func categoryMembers(_ category: String, limit: Int, newestFirst: Bool = false) async throws -> [String] {
        guard limit > 0 else { return [] }
        let title = category.hasPrefix("Category:") ? category : "Category:" + category
        var seenCursors: Set<String> = []
        var continuation: [String: String] = [:]
        var titles: [String] = []
        repeat {
            let response = try await query([
                .init(name: "list", value: "categorymembers"),
                .init(name: "cmtitle", value: title.replacingOccurrences(of: " ", with: "_")),
                .init(name: "cmsort", value: "sortkey"),
                .init(name: "cmdir", value: newestFirst ? "desc" : "asc"),
                .init(name: "cmlimit", value: String(min(500, limit - titles.count))),
            ] + continuation.keys.sorted().map { URLQueryItem(name: $0, value: continuation[$0]) })
            guard let members = response.query?.categorymembers else { throw CatalogError.malformed }
            titles += members.map(\.title)
            continuation = response.continuation ?? [:]
        } while titles.count < limit && continuation["cmcontinue"].map({ seenCursors.insert($0).inserted }) == true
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
        let data = try await CatalogHTTP.get(request, session: session)
        guard let decoded = try? JSONDecoder().decode(Response.self, from: data), decoded.error == nil else {
            throw CatalogError.malformed
        }
        return decoded
    }

    private struct Response: Decodable {
        struct APIError: Decodable { let code: String }
        struct Query: Decodable {
            let pages: Pages?
            let categorymembers: [Member]?
        }
        struct Member: Decodable { let title: String }
        struct ImageInfo: Decodable { let url: String? }
        struct Page: Decodable {
            let title: String
            let revisions: [Revision]?
            let imageinfo: [ImageInfo]?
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
        guard url.scheme?.lowercased() == "https", url.host() != nil, url.user == nil, url.password == nil else {
            return nil
        }
        return url
    }

    static func https(_ text: String) -> URL? {
        URL(string: text).flatMap(https)
    }
}
