import Foundation
import Testing
@testable import StationCore

struct CompanionWikiManifestHardeningTests {
    @Test func nonpositivePrefixesPreserveWhitespaceAndSpans() {
        let mechanic = StructuredMechanic(paragraphs: [
            .init(spans: [.init(text: "  Gain ", style: .plain), .init(text: "Energy", style: .highlighted)]),
        ])
        #expect(mechanic.droppingPrefix(-1) == mechanic)
        #expect(mechanic.droppingPrefix(0) == mechanic)
        #expect(mechanic.droppingPrefix(6).text == "Energy")
        let empty = StructuredMechanic(paragraphs: [])
        #expect(empty.droppingPrefix(1) == empty)
        let emptyFirst = StructuredMechanic(paragraphs: [.init(spans: [])] + mechanic.paragraphs)
        #expect(emptyFirst.droppingPrefix(1) == emptyFirst)
    }

    @Test func conditionDefaultsOnlyWhenNoCountsFitInAnInt() {
        let overflow = String(repeating: "9", count: 40)
        let mechanic = WikiTemplateParser.structured("If \(overflow)/\(overflow) agents are present: Gain Energy.")
        let (condition, effect) = WikiCondition.split(mechanic)
        #expect(condition?.minimumCounts == [1])
        #expect(effect.text == "Gain Energy.")
        let mixed = WikiTemplateParser.structured("If 2/\(overflow)/3 agents are present: Gain Energy.")
        #expect(WikiCondition.split(mixed).0?.minimumCounts == [2, 3])
    }

    @Test func tableRecoversAfterStrayClosersAndKeepsNestedMarkupInItsCell() {
        let nested = "<table><tr><td>inner</td></tr></table>"
        let markup = "</table></table><table><tr><td>before\(nested)after</td></tr></table>\(nested)"
        let rows = WikiHTMLTable.rows(in: markup)
        #expect(rows.map { $0.map(\.markup) } == [["before\(nested)after"]])
    }

    @Test func implicitCellAndRowEndsPreserveHeadersSpansAndEmptyCells() throws {
        let markup = "<table><tr><th colspan='2'>Level<th>Value</tr><tr><td>One<td><tr><td>Two<td>20</table>"
        let rows = WikiHTMLTable.rows(in: markup)
        #expect(rows.map { $0.map(\.markup) } == [["Level", "Value"], ["One", ""], ["Two", "20"]])
        let headers = try #require(rows.first)
        #expect(headers.map(\.isHeader) == [true, true])
        #expect(headers.map(\.span) == [2, 1])
    }

    @Test func artworkAllowsMixedCaseHostsButStillRequiresAnExactHTTPSMatch() throws {
        let allowed = try #require(URL(string: "https://Enka.Network/icon.png"))
        let cdn = try #require(URL(string: "https://Act-Upload.HoYoverse.com/icon.png"))
        let unrelated = try #require(URL(string: "https://Enka.Network.example.test/icon.png"))
        let insecure = try #require(URL(string: "http://Enka.Network/icon.png"))
        #expect(CodexArtwork.allowed(allowed))
        #expect(CodexArtwork.allowed(cdn))
        #expect(!CodexArtwork.allowed(unrelated))
        #expect(!CodexArtwork.allowed(insecure))
    }

    @Test(arguments: [false, true])
    func manifestFollowsOnlyHTTPSRedirects(secure: Bool) async throws {
        let folder = TemporaryFolder()
        let url = try #require(URL(string: "https://assets.example.test/manifest.json"))
        let target = "\(secure ? "https" : "http")://assets.example.test/final.json"
        let server = StubServer { request in
            request.url == url ? .redirect(to: target) : .json(#"{"schemaVersion":2}"#)
        }
        let artwork = CodexArtwork(cacheDirectory: folder.url, session: server.session)
        if secure {
            #expect(try await artwork.loadManifest(from: url).schemaVersion == 2)
            #expect(server.requests.map(\.url.absoluteString) == [url.absoluteString, target])
        } else {
            await #expect(throws: URLError(.unsupportedURL)) { try await artwork.loadManifest(from: url) }
            #expect(server.requests.map(\.url) == [url])
        }
    }

    @Test func cancelledCallerCannotReadCachedManifest() async throws {
        let folder = TemporaryFolder()
        let url = try #require(URL(string: "https://assets.example.test/manifest.json"))
        let server = StubServer { _ in .json(#"{"schemaVersion":2}"#) }
        let artwork = CodexArtwork(cacheDirectory: folder.url, session: server.session)
        let manifest = try await artwork.loadManifest(from: url)
        #expect(manifest.schemaVersion == 2)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await artwork.loadManifest(from: url)
        }
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        #expect(server.requests.count == 1)
    }

    @Test func cancelledCallerCannotReadCachedBoss() async throws {
        let folder = TemporaryFolder()
        let server = StubServer { _ in
            .json(#"{"query":{"pages":[{"title":"Sentinel","revisions":[{"*":"{{Enemy Infobox|name=Sentinel}}"}]}]}}"#)
        }
        let client = BossIntelClient(session: server.session, cacheDirectory: folder.url)
        let boss = try await client.boss(named: "Sentinel")
        #expect(boss.name == "Sentinel")
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await client.boss(named: "Sentinel")
        }
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        #expect(server.requests.count == 1)
    }

    @Test(arguments: ["Missing infobox", "{{Agent Infobox}}{{Skill Table}}", "{{Agent Infobox|image=Agent.png}}"])
    func cancellationAfterArticleSkipsAlternateExpansionAndPortrait(_ markup: String) async throws {
        let known = try #require(PublicCatalog.bundled.agent(named: "Nicole"))
        try #require(known.name != known.fullName)
        let wiki = CancellingWiki(title: known.fullName, markup: markup)
        let task = Task {
            try await AgentKitClient.loadKit(title: known.fullName, known: known, wiki: wiki)
        }
        await #expect(throws: CancellationError.self) { _ = try await task.value }
    }

    @Test func ticketLookupHandlesExtremeMonthsAndClockLimits() {
        let clock = GameClock(utcOffsetSeconds: 0)
        #expect(InterKnotTicketCatalog.ticket(forMonth: Int.min) == nil)
        #expect(InterKnotTicketCatalog.ticket(forMonth: Int.max) == nil)
        let earliest = Date(timeIntervalSince1970: -.infinity)
        let latest = Date(timeIntervalSince1970: .infinity)
        #expect(InterKnotTicketCatalog.ticket(at: earliest, clock: clock).month == 1)
        #expect(InterKnotTicketCatalog.ticket(at: latest, clock: clock).month == 12)
    }
}

private struct CancellingWiki: AgentKitWiki {
    let title: String
    let markup: String

    func article(_ requested: String) async throws -> WikiArticle? {
        #expect(requested == title)
        withUnsafeCurrentTask { $0?.cancel() }
        return WikiArticle(title: title, markup: markup)
    }

    func expand(_ template: WikiTemplateParser.Template, defaultSubject: String?) async throws -> String {
        Issue.record("Requested skill expansion after cancellation")
        return ""
    }

    func imageURL(_ file: String?) async throws -> URL? {
        Issue.record("Requested portrait after cancellation")
        return nil
    }
}
