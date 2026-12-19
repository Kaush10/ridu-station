import Foundation
import Testing

struct PublicBoundaryTests {
    static let boundary = PublicBoundary(allowedImports: ["Foundation", "Security", "CryptoKit", "SwiftData", "Synchronization"])

    nonisolated struct Probe: Sendable, CustomTestStringConvertible {
        let rule: String
        let file: String
        let bad: String
        let caught: [String]
        let legal: String

        var testDescription: String { rule }
    }

    nonisolated static let probes: [Probe] = [
        Probe(rule: "imports", file: "Probe.swift",
              bad: "import Foundation\n@preconcurrency import SwiftUI\nimport struct \u{4b}aushAPI.ZZZClient",
              caught: ["Probe.swift:2 imports SwiftUI", "Probe.swift:3 imports \u{4b}aushAPI", "Probe.swift:3 mentions \u{4b}aushAPI"],
              legal: "import Foundation\nimport struct CryptoKit.SHA256"),
        Probe(rule: "Personal hosts in strings", file: "Probe.swift",
              bad: #"let host = "\#u{67}lassbox.local""#, caught: ["Probe.swift:1 mentions \u{47}lassbox"],
              legal: #"let host = "sg-public-api.hoyolab.com""#),
        Probe(rule: "the Personal repository", file: "Probe.swift",
              bad: "let repo = \"github.com/Kaush10/\u{6b}aushos-mobile\"\nlet path = \"/\u{4b}AUSHOS/Packages\"",
              caught: ["Probe.swift:1 mentions \u{4b}aushOS", "Probe.swift:2 mentions \u{4b}aushOS"],
              legal: #"let archive = UTType("com.kaush.stationpublic.archive")"#),
        Probe(rule: "Personal names in JSON", file: "probe.json",
              bad: #"{"source": "\#u{4f}neDragon", "art": "\#u{6c}abart/hero.png"}"#,
              caught: ["probe.json:1 mentions \u{4f}neDragon", "probe.json:1 mentions \u{4c}abArt"],
              legal: #"{"source": "enka", "art": "https://example.invalid/hero.png"}"#),
        Probe(rule: "Tailscale addresses", file: "Probe.swift",
              bad: #"let pc = URL(string: "http://100.101.7.42:8080")"#, caught: ["Probe.swift:1 mentions 100.101.7.42"],
              legal: "let share = 100.0 * 3 / 4\nlet version = \"1.100.2.3\""),
        Probe(rule: "the private font", file: "Probe.swift",
              bad: "let face = Font.custom(\"\u{4d}atter\", size: 12)\nlet bold = \"\u{4d}atter-Bold\"",
              caught: ["Probe.swift:1 mentions \u{4d}atter", "Probe.swift:2 mentions \u{4d}atter"],
              legal: "Text(\"It doesn't \u{6d}atter\")\nlet note = \"\u{4d}atters most\""),
        Probe(rule: "\u{4a}ane identifiers", file: "Probe.swift",
              bad: "import \u{4a}aneStage\nlet stage = \u{4a}aneStage()\n\u{4a}ane.start()\nlet line = \"\\(\u{4a}aneVoice.name) says\"",
              caught: ["Probe.swift:1 imports \u{4a}aneStage", "Probe.swift:1 mentions \u{4a}aneStage", "Probe.swift:2 mentions \u{4a}aneStage",
                       "Probe.swift:3 mentions \u{4a}ane", "Probe.swift:4 mentions \u{4a}aneVoice"],
              legal: "let agent = \"\u{4a}ane\"\nlet full = \"\u{4a}ane Doe \\(level)\"\nlet note = \"\"\"\n    \u{4a}ane, Physical\n    \"\"\""),
        Probe(rule: "\u{4a}ane in fixture JSON", file: "probe.json",
              bad: #"{"host": "\#u{67}lassbox"}"#, caught: ["probe.json:1 mentions \u{47}lassbox"],
              legal: #"{"name": "\#u{4a}ane Doe", "agent": "\#u{4a}ane"}"#),
        Probe(rule: "private app identifiers", file: "Probe.swift",
              bad: "let library = \u{41}rchiveLibrary()\n\u{41}rchive.open()",
              caught: ["Probe.swift:1 mentions \u{41}rchiveLibrary", "Probe.swift:2 mentions \u{41}rchive"],
              legal: "let archive = PublicArchive()\nlet endgame: EndgameArchive\n// the archive starts today\nText(\"\u{41}rchive starts today.\")"),
        Probe(rule: "private compile branches", file: "Probe.swift",
              bad: "#if PRIVATE\n#elseif PERSONAL && DEBUG\n#elseif canImport(\u{4b}aushKit)\n#endif",
              caught: ["Probe.swift:1 compiles on PRIVATE", "Probe.swift:2 compiles on PERSONAL",
                       "Probe.swift:3 mentions \u{4b}aushKit", "Probe.swift:3 compiles on canImport(\u{4b}aushKit)"],
              legal: "#if DEBUG\n#elseif os(iOS) || targetEnvironment(simulator)\n#elseif canImport(Security) // keychain\n#endif"),
        Probe(rule: "Ceremony Lab compile branch", file: "Probe.swift",
              bad: "#if TESTFLIGHT\n#endif", caught: ["Probe.swift:1 compiles on TESTFLIGHT"],
              legal: "#if DEBUG || TESTFLIGHT\n#endif"),
        Probe(rule: "paid UI compile branch", file: "Probe.swift",
              bad: "#if RIDU_PAID_PASS && PRIVATE\n#endif", caught: ["Probe.swift:1 compiles on PRIVATE"],
              legal: "#if RIDU_PAID_PASS && os(iOS)\n#endif"),
        Probe(rule: "local icons compile branch", file: "Probe.swift",
              bad: "#if RIDU_LOCAL_ICONS && PRIVATE\n#endif", caught: ["Probe.swift:1 compiles on PRIVATE"],
              legal: "#if RIDU_PAID_PASS && !RIDU_LOCAL_ICONS && os(iOS)\n#endif"),
    ]

    @Test(arguments: probes) func eachRuleCatchesTheBadCaseAndPassesTheLegalOne(_ probe: Probe) {
        #expect(Self.boundary.violations(in: probe.bad, file: probe.file) == probe.caught)
        #expect(Self.boundary.violations(in: probe.legal, file: probe.file) == [])
    }

    @Test func aPrivateEmailIsCaughtByItsDigestInAnyCase() {
        let boundary = PublicBoundary(allowedImports: [], emailDigests: [PublicBoundary.digest("someone@example.com")])

        #expect(boundary.violations(in: #"let contact = "SomeOne@Example.com""#, file: "Probe.swift") == [
            "Probe.swift:1 mentions a private email",
        ])
        #expect(boundary.violations(in: #"{"support": "help@example.com", "at": "@someone"}"#, file: "probe.json") == [])
        #expect(PublicBoundary.digest("someone@example.com") == "72497f475e4f76d0b28f57c73a084ece576d170874eba3ee2609d9afe4b71aab")
        #expect(PublicBoundary.privateEmailDigests.count == 1)
    }

    @Test func aPrivateWordIsCaughtInsideAnyRunOfLettersInAnyCase() {
        let boundary = PublicBoundary(allowedImports: [], words: [PublicBoundary.HashedWord("globex")])

        #expect(boundary.violations(in: #"let mail = "someone@GLOBEX.edu""# + "\nlet sso = \"uglobex.example\"\nGlobexLogin()",
                                    file: "Probe.swift") == [
            "Probe.swift:1 mentions a private word", "Probe.swift:2 mentions a private word",
            "Probe.swift:3 mentions a private word",
        ])
        #expect(boundary.violations(in: #"{"note": "Globe x2, glob ex, globe-x"}"#, file: "probe.json") == [])
        #expect(PublicBoundary.HashedWord("GlobEx") == PublicBoundary.HashedWord(
            length: 6, digest: "5bc1a08d28e40fe79ca3ecb077b3bd14ff00df9bad0c4a0d74ecd0805ecf0b1f"))
        #expect(PublicBoundary.privateWords.map(\.length) == [8])
    }

    @Test func fontFilesAnywhereButTheBuildFolderAreCaught() throws {
        let root = try Self.scratchPackage([
            "Sources/StationCore/Bundled/\u{4d}atter-Regular.OTF", "Tests/Fixtures/face.woff2", "font.ttc",
            ".build/checkouts/vendor/face.ttf", "Sources/StationCore/Bundled/catalog.json",
        ])
        defer { try? FileManager.default.removeItem(at: root) }

        #expect(try Self.boundary.fontFiles(packageRoot: root).sorted() == [
            "Sources/StationCore/Bundled/\u{4d}atter-Regular.OTF", "Tests/Fixtures/face.woff2", "font.ttc",
        ])
    }

    @Test func binariesUnderSourcesMustBeOnTheMediaList() throws {
        let root = try Self.scratchPackage([
            "Sources/Kit/Bundled/Wordmarks/today.png", "Sources/Kit/Bundled/Rewards/polychrome.png",
            "Sources/Kit/Bundled/Art/hero.webp", "Sources/Kit/Bundled/blob", "Sources/Kit/Bundled/feed.json",
            "Sources/Kit/Notes.md", "Sources/Kit/.DS_Store",
        ])
        defer { try? FileManager.default.removeItem(at: root) }
        let boundary = PublicBoundary(allowedImports: [], allowedMedia: ["Kit/Bundled/Wordmarks/today.png"])

        #expect(try boundary.unlistedMedia(packageRoot: root).sorted() == [
            "Kit/Bundled/Art/hero.webp", "Kit/Bundled/Rewards/polychrome.png", "Kit/Bundled/blob",
        ])
    }

    @Test func theSourceScanReadsSwiftAndJSONUnderSourcesOnly() throws {
        let root = try Self.scratchPackage([
            "Sources/Kit/Shell.swift": "import \u{4b}aushKit", "Sources/Kit/Bundled/feed.json": #"{"host": "\#u{67}lassbox"}"#,
            "Tests/KitTests/Probe.swift": "import \u{4b}aushKit", "Sources/Kit/Notes.md": "\u{4b}aushKit",
        ])
        defer { try? FileManager.default.removeItem(at: root) }

        #expect(try Self.boundary.sourceViolations(packageRoot: root).sorted() == [
            "Kit/Bundled/feed.json:1 mentions \u{47}lassbox", "Kit/Shell.swift:1 imports \u{4b}aushKit", "Kit/Shell.swift:1 mentions \u{4b}aushKit",
        ])
    }

    @Test func aFolderScanReadsSwiftJSONPropertyListsAndEntitlements() throws {
        let root = try Self.scratchPackage([
            "Info.plist": "<string>\u{67}lassbox.local</string>\n<string>$(STATION_PUBLIC_APP_GROUP)</string>",
            "Widgets.entitlements": "<string>http://100.\u{36}4.0.1</string>\n<string>group.com.kaush.stationpublic</string>",
            "Sources/Bundle.swift": "import \u{4b}aushAPI", "Sources/feed.json": #"{"agent": "\#u{4a}ane"}"#, "Notes.md": "\u{4b}aushKit",
        ])
        defer { try? FileManager.default.removeItem(at: root) }

        #expect(try Self.boundary.violations(under: root).sorted() == [
            "Info.plist:1 mentions \u{47}lassbox", "Sources/Bundle.swift:1 imports \u{4b}aushAPI",
            "Sources/Bundle.swift:1 mentions \u{4b}aushAPI", "Widgets.entitlements:1 mentions 100.\u{36}4.0.1",
        ])
    }

    private static func scratchPackage(_ files: [String]) throws -> URL {
        try scratchPackage(Dictionary(uniqueKeysWithValues: files.map { ($0, "\u{0}\u{1}") }))
    }

    private static func scratchPackage(_ files: [String: String]) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: "boundary-\(UUID().uuidString)")
        for (file, contents) in files {
            let url = root.appending(path: file)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: url)
        }
        return root
    }
}
