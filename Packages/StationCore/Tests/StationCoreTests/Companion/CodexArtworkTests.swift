import Foundation
import StationCore
import Synchronization
import Testing

struct CodexArtworkTests {
    @Test func cancelledDiscDoesNotStartAnIconRequest() async throws {
        let folder = TemporaryFolder()
        let engine = try #require(PublicCatalog.bundled.wEngine(14137))
        let server = StubServer { _ in .failure(.cancelled) }
        let artwork = CodexArtwork(cacheDirectory: folder.url, session: server.session)
        await #expect(throws: CancellationError.self) { try await artwork.wEngineArt(for: engine, animated: true) }
        #expect(!CodexArtwork.canStillLoad(after: CancellationError()))
        #expect(server.requests.count == 1)
    }

    @Test func anInterruptedTransferCanRecoverOnTheNextLoad() async throws {
        let folder = TemporaryFolder()
        let url = try #require(URL(string: "https://enka.network/art.png"))
        let bytes = Data("RIFF0000WEBPVP8X".utf8)
        let interrupted = Mutex(true)
        let server = StubServer { _ in
            .json(200, interrupted.withLock { $0 } ? bytes.prefix(8) : bytes, headers: ["Content-Length": "\(bytes.count)"])
        }
        let artwork = CodexArtwork(cacheDirectory: folder.url, session: server.session)
        let error = await #expect(throws: CompanionAssetError.self) { try await artwork.load(url) }
        #expect(CodexArtwork.canStillLoad(after: try #require(error)))
        interrupted.withLock { $0 = false }
        #expect(try await artwork.load(url).bytes == bytes)
    }

    @Test func aMissingFallbackDoesNotHideAnOfflinePrimary() async throws {
        let folder = TemporaryFolder()
        let primary = try #require(URL(string: "https://enka.network/primary.png"))
        let fallback = try #require(URL(string: "https://enka.network/fallback.png"))
        let server = StubServer { request in
            request.url == primary ? .failure(.notConnectedToInternet) : .json("missing", status: 404)
        }
        let artwork = CodexArtwork(cacheDirectory: folder.url, session: server.session)
        let error = await #expect(throws: (any Error).self) { try await artwork.load(candidates: [primary, fallback]) }
        #expect(CodexArtwork.canStillLoad(after: try #require(error)))
        #expect(server.requests.map(\.url) == [primary, fallback])
    }

    @Test func discLookupUsesTheConfiguredNegativeCacheLifetime() async throws {
        let folder = TemporaryFolder()
        let engine = try #require(PublicCatalog.bundled.wEngine(14137))
        let server = StubServer { _ in .json("missing", status: 404) }
        let artwork = CodexArtwork(cacheDirectory: folder.url, session: server.session, manifest: nil, negativeCacheTTL: 0)
        for _ in 0..<2 {
            await #expect(throws: CompanionAssetError.httpStatus(404)) { try await artwork.wEngineDiscURL(for: engine) }
        }
        #expect(server.requests.count == 2)
    }

    @Test(arguments: ["http://sg-wiki-api-static.hoyolab.com/list", "https://other.example.test/list"])
    func discLookupRejectsRedirectsAwayFromTheWikiAPI(target: String) async throws {
        let folder = TemporaryFolder()
        let engine = try #require(PublicCatalog.bundled.wEngine(14137))
        let server = StubServer { request in
            request.url.lastPathComponent == "get_entry_page_list" ? .redirect(to: target)
                : .json(#"{"retcode":0,"data":{"total":1,"list":[{"entry_page_id":"1","name":"Other"}]}}"#)
        }
        let artwork = CodexArtwork(cacheDirectory: folder.url, session: server.session)
        await #expect(throws: URLError(.unsupportedURL)) { try await artwork.wEngineDiscURL(for: engine) }
        #expect(server.requests.count == 1)
        #expect(await artwork.diskUsageBytes() == 0)
    }

    @Test func shippedArtLocationsOnlyContainSourceURLs() throws {
        let catalog = PublicCatalog.bundled
        let yixuan = try #require(catalog.agent(AgentID(1371)))
        #expect(CodexArtwork.icon(for: yixuan.attribute, subAttribute: yixuan.subAttribute) != CodexArtwork.icon(for: .ether))
        #expect(CodexArtwork.icon(for: .armorer)?.host() == "act-webstatic.hoyoverse.com")
        let butler = try #require(catalog.bangboos.first { $0.id == 54004 })
        #expect(CodexArtwork.bangbooPortrait(butler)?.host() == "act-webstatic.hoyoverse.com")
        #expect(catalog.bangboos.compactMap(CodexArtwork.bangbooPortrait).count == 43)
        #expect(catalog.bangboos.compactMap(CodexArtwork.bangbooIcon).count == 43)
        #expect(CodexArtwork.materialIcon(named: "Tuning Calibrator")?.host() == "act-webstatic.hoyoverse.com")
        #expect(CodexArtwork.materialIcon(named: "Unknown material") == nil)
        let woodpecker = try #require(catalog.discSet(31000))
        #expect(CodexArtwork.discFace(for: woodpecker)?.absoluteString == "https://enka.network/ui/zzz/SuitWoodpeckerElectro.png")
        #expect(catalog.discSets.compactMap { CodexArtwork.discFace(for: $0) }.count == 32)
        let factions = Set(catalog.agents.compactMap(\.faction))
        #expect(factions.count == 22)
        #expect(factions.allSatisfy { CodexArtwork.icon(forFaction: $0)?.host() == "act-webstatic.hoyoverse.com" })
        #expect(CodexArtwork.icon(forFaction: "Ridu Times") == nil)
    }

    @Test func prefersOnlyInterfaceArtAndRecoversFromDiskOffline() async throws {
        let engine = try #require(PublicCatalog.bundled.wEngine(14137))
        let disc = "https://act-upload.hoyoverse.com/engine-interface.gif"
        let bytes = Data("RIFF0000WEBPVP8X".utf8)
        let gallery = try JSONEncoder().encode([
            "list": [["key": "W-Engine Animation", "img": "https://act-upload.hoyoverse.com/turntable.gif"],
                     ["key": "Interface Animation\n", "img": disc + "\n"]],
        ])
        let page = try JSONSerialization.data(withJSONObject: [
            "retcode": 0, "data": ["page": ["modules": [["name": "Gallery", "components": [
                ["component_id": "gallery_character", "data": String(decoding: gallery, as: UTF8.self)],
            ]]]]],
        ])
        let online = StubServer { request in
            switch request.url.lastPathComponent {
            case "get_entry_page_list": .json("""
                {"retcode":0,"data":{"total":"1","list":[{"entry_page_id":"782","name":"Qingming Birdcage"}]}}
                """)
            case "entry_page" where request.query("entry_page_id") == "782": .json(200, page)
            case "engine-interface.gif": .json(200, bytes, headers: ["Content-Type": "image/gif"])
            default: .failure(.resourceUnavailable)
            }
        }
        let directory = EnkaFixtures.temporaryDirectory()
        let first = CodexArtwork(cacheDirectory: directory, session: online.session)
        let asset = try await first.wEngineArt(for: engine, animated: true)
        #expect(asset.url.absoluteString == disc)
        #expect(asset.format == .webP)
        #expect(asset.bytes == bytes)

        let offline = StubServer { _ in .failure(.notConnectedToInternet) }
        let next = CodexArtwork(cacheDirectory: directory, session: offline.session)
        let saved = try await next.wEngineArt(for: engine, animated: true)
        #expect(saved.url.absoluteString == disc)
        #expect(saved.bytes == bytes)
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await next.wEngineDiscURL(for: engine)
        }
        await #expect(throws: CancellationError.self) { try await cancelled.value }
    }

    @Test(arguments: [("984", 13019, "ja-jp", "装備画面"), ("3", 13101, "ko-kr", "클로즈업 시연 2"),
                      ("964", 14148, "ja-jp", "装備画面"), ("936", 13144, "ja-jp", "装備画面")])
    func findsTheEquipmentDiscWhenEnglishOnlyHasATurntable(id: String, engineID: Int, language: String, label: String) async throws {
        let engine = try #require(PublicCatalog.bundled.wEngine(engineID))
        let disc = "https://Act-Webstatic.HoYoverse.com/disc.gif"
        func page(_ items: [[String: String]]) throws -> Data {
            let gallery = try JSONEncoder().encode(["list": items])
            return try JSONSerialization.data(withJSONObject: [
                "retcode": 0, "data": ["page": ["modules": [["components": [
                    ["component_id": "gallery_character", "data": String(decoding: gallery, as: UTF8.self)],
                ]]]]],
            ])
        }
        let turntableLabel = [14148, 13144].contains(engineID) ? "Interface Animation" : "W-Engine Animation"
        let english = try page([
            ["key": turntableLabel, "img": "https://act-upload.hoyoverse.com/spin.gif"],
            ["key": "Interface Animation", "img": ""],
            ["key": "Interface Animation", "img": "https://example.org/other.gif"],
        ])
        let localized = try page([
            ["key": "倉庫画面", "img": "https://act-upload.hoyoverse.com/turntable.gif"],
            ["key": label, "img": disc],
        ])
        let server = StubServer { request in
            switch request.url.lastPathComponent {
            case "get_entry_page_list": .json("""
                {"retcode":0,"data":{"total":1,"list":[{"entry_page_id":"\(id)","name":"\(engine.name)"}]}}
                """)
            case "entry_page" where request.query("entry_page_id") == id:
                .json(200, request.header("x-rpc-language") == language ? localized : english)
            default: .failure(.resourceUnavailable)
            }
        }
        let artwork = CodexArtwork(cacheDirectory: EnkaFixtures.temporaryDirectory(), session: server.session)
        let url = try await artwork.wEngineDiscURL(for: engine)
        #expect(url?.absoluteString == disc)
    }

    @Test func fallsBackToEnkaWhenAnimationMetadataIsUnavailable() async throws {
        let engine = try #require(PublicCatalog.bundled.wEngine(14137))
        let pngSignature = Data([137, 80, 78, 71, 13, 10, 26, 10])
        let server = StubServer { request in
            request.url == engine.icon ? .json(200, pngSignature) : .failure(.notConnectedToInternet)
        }
        let artwork = CodexArtwork(cacheDirectory: EnkaFixtures.temporaryDirectory(), session: server.session)
        let fallback = try await artwork.wEngineArt(for: engine, animated: true)
        #expect(fallback.url == engine.icon)
        #expect(fallback.format == .png)
        #expect(fallback.bytes == pngSignature)
    }

    @Test(arguments: [(StubReply.failure(.notConnectedToInternet), true), (.json("busy", status: 503), true),
                      (.json("slow down", status: 429), false), (.json("no", status: 403), false),
                      (.json("missing", status: 404), false), (.json("<html>"), false)])
    func aDiscCanStillLoadUnlessTheWikiRefusedIt(reply: StubReply, canStillLoad: Bool) async throws {
        let engine = try #require(PublicCatalog.bundled.wEngine(14137))
        let server = StubServer { _ in reply }
        let artwork = CodexArtwork(cacheDirectory: EnkaFixtures.temporaryDirectory(), session: server.session)
        let error = await #expect(throws: (any Error).self) { try await artwork.wEngineDisc(for: engine) }
        #expect(CodexArtwork.canStillLoad(after: try #require(error)) == canStillLoad)
    }
}
