import Foundation

/// A ticket on the wiki that the catalog doesn't have.
struct InterKnotTicketUpload {
    let file: String
    let url: URL
    let sha1: String

    /// Names the art rather than the file, so a new upload over an old name is measured again.
    var stem: String { "wiki-" + sha1 }
}

extension MediaWikiClient {
    /// The uploads named for a month, in name order, that have a ticket's size.
    func ticketUploads(in monthName: String) async throws -> [InterKnotTicketUpload] {
        let prefix = "Ticket_" + monthName
        var request = URLRequest(url: apiURL.appending(queryItems: [
            .init(name: "action", value: "query"),
            .init(name: "format", value: "json"),
            .init(name: "list", value: "allimages"),
            .init(name: "aiprefix", value: InterKnotTicketCatalog.filePrefix + prefix),
            .init(name: "aiprop", value: "url|size|mime|sha1"),
            .init(name: "ailimit", value: "20"),
        ]))
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("StationCore/1.0 (Zenless Zone Zero public data client)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await CompanionHTTP.data(for: request, session: session, retryPolicy: retryPolicy)
        guard (200..<300).contains(response.statusCode) else { throw CatalogError.httpStatus(response.statusCode) }
        guard let listing = try? JSONDecoder().decode(TicketListing.self, from: data) else {
            throw CatalogError.malformed
        }

        let size = InterKnotTicketCutoutProcessor.originalSize
        var seen: Set<String> = []
        return listing.query.allimages.compactMap { image in
            guard image.name.hasPrefix(InterKnotTicketCatalog.filePrefix) else { return nil }
            let file = String(image.name.dropFirst(InterKnotTicketCatalog.filePrefix.count))
            let edition = file.dropFirst(prefix.count)
            guard file.hasPrefix(prefix), edition == ".png" || edition.hasPrefix("_"),
                  image.mime == "image/png", image.width == Int(size.width), image.height == Int(size.height),
                  image.sha1.wholeMatch(of: /[0-9a-f]{40}/) != nil, let url = CompanionURL.https(image.url),
                  !InterKnotTicketCatalog.tickets.contains(where: { $0.sourceFile == file }),
                  seen.insert(image.sha1).inserted else { return nil }
            return InterKnotTicketUpload(file: file, url: url, sha1: image.sha1)
        }
    }

    private struct TicketListing: Decodable {
        struct Query: Decodable {
            let allimages: [Image]

            private enum CodingKeys: CodingKey { case allimages }

            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                var images = try container.nestedUnkeyedContainer(forKey: .allimages)
                allimages = images.decodeLossyElements(of: Image.self)
            }
        }
        struct Image: Decodable {
            let name: String
            let url: String
            let mime: String
            let sha1: String
            let width: Int
            let height: Int
        }

        let query: Query
    }
}
