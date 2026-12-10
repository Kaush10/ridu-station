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
    }

    private struct EnginePage: Decodable {
        struct Module: Decodable {
            struct Component: Decodable {
                let componentId: String
                let data: String
            }
            let name: String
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
            let img: URL
        }
        let list: [Item]
    }

    private struct Disc: Codable, Sendable {
        let url: URL?
    }

    private static let api = URL(string: "https://sg-wiki-api-static.hoyolab.com/hoyowiki/zzz/wapi")!
    private let session: URLSession
    private let engines: CompanionCache<[String: String]>
    private let discs: CompanionCache<Disc>

    init(session: URLSession, directory: URL) {
        self.session = session
        engines = CompanionCache(directory: directory, namespace: "hoyowiki-engine-list", freshFor: 86_400, now: { Date() })
        discs = CompanionCache(directory: directory, namespace: "hoyowiki-engine-discs", freshFor: 7 * 86_400, now: { Date() })
    }

    static func isCDN(_ url: URL) -> Bool {
        CompanionURL.https(url) != nil && ["act-upload.hoyoverse.com", "act-webstatic.hoyoverse.com"].contains(url.host())
    }

    func interfaceAnimation(named name: String) async throws -> URL? {
        let entries = try await engines.value(for: "en-us", staleWhileRevalidate: true) { try await loadEngines() }
        guard let id = entries[name], !id.isEmpty, id.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return try await discs.value(for: id, staleWhileRevalidate: true) {
            var url = URLComponents(url: Self.api.appending(path: "entry_page"), resolvingAgainstBaseURL: false)!
            url.queryItems = [URLQueryItem(name: "entry_page_id", value: id)]
            let page: EnginePage = try await fetch(URLRequest(url: url.url!))
            guard let component = page.page.modules.first(where: { $0.name == "Gallery" })?
                .components.first(where: { $0.componentId == "gallery_character" }) else { return Disc(url: nil) }
            let gallery = try JSONDecoder().decode(Gallery.self, from: Data(component.data.utf8))
            let labelled = gallery.list.first {
                $0.key.localizedCaseInsensitiveContains("interface animation") && Self.isCDN($0.img)
            }?.img
            // These entries have two empty keys. The handoff identifies the disc by its asset name.
            let override = Self.unlabelledDiscs[id].flatMap { file in
                gallery.list.first { $0.img.lastPathComponent == file && Self.isCDN($0.img) }?.img
            }
            return Disc(url: labelled ?? override)
        }.url
    }

    private func loadEngines() async throws -> [String: String] {
        var entries: [String: String] = [:]
        let size = 30
        for page in 1...20 {
            var request = URLRequest(url: Self.api.appending(path: "get_entry_page_list"))
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data("""
                {"filters":[],"menu_id":"11","page_num":\(page),"page_size":\(size),"use_es":true}
                """.utf8)
            let result: EngineList = try await fetch(request)
            for row in result.list { entries[row.name] = row.entryPageId }
            if page * size >= result.total { return entries }
            guard result.list.count == size else { break }
        }
        throw URLError(.cannotDecodeContentData)
    }

    private func fetch<Payload: Decodable>(_ input: URLRequest) async throws -> Payload {
        var request = input
        request.httpShouldHandleCookies = false
        request.setValue("en-us", forHTTPHeaderField: "x-rpc-language")
        request.setValue("zzz", forHTTPHeaderField: "x-rpc-wiki_app")
        request.setValue("https://wiki.hoyolab.com", forHTTPHeaderField: "Origin")
        request.setValue("https://wiki.hoyolab.com", forHTTPHeaderField: "Referer")
        let (data, response) = try await session.httpData(for: request)
        guard (200..<300).contains(response.statusCode), response.url?.host() == Self.api.host() else {
            throw URLError(.badServerResponse)
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let envelope = try decoder.decode(Envelope<Payload>.self, from: data)
        guard envelope.retcode == 0, let payload = envelope.data else { throw URLError(.cannotDecodeContentData) }
        return payload
    }

    private static let unlabelledDiscs = [
        "1237": "2edc2b38fa058b7c89da893b75550d94_6035647859589648294.gif",
    ]
}
