import CryptoKit
import Foundation
import Testing

struct PublicBoundaryTests {
    nonisolated static let packageRoot = URL(filePath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    private static let textExtensions: Set<String> = ["swift", "json", "md", "txt", "plist", "entitlements", "yml", "yaml"]
    private static let ignoredDirectories: Set<String> = [".build", ".git", ".swiftpm"]
    private static let privateWordDigests = [
        bytes("52c279ad597187db0cdc6246fd652bfd0ad9b299bfae17faca29906fe3523a6a"),
        bytes("8b0506e1488366c8a14e2e9a5a1a4e800476f7d01a7cba81481721b7339f15b8"),
    ]
    private static let privateEmailDigest = bytes("78f5a72b30b28528f2cf325cfe06176d7b5fb29109a289bd17b985f12f56bb02")

    private static let allowedImports: Set<String> = ["CryptoKit", "Foundation", "OSLog", "PackageDescription", "Security",
                                                      "StationCore", "Synchronization", "Testing"]
    private static let ticketImageImports: Set<String> = ["Compression", "CoreGraphics", "ImageIO", "UniformTypeIdentifiers"]
    private static let ticketImageFiles: Set<String> = [
        "Sources/StationCore/Companion/InterKnotTicketCutoutProcessor.swift",
        "Sources/StationCore/Companion/StraightPNG.swift",
        "Tests/StationCoreTests/Companion/InterKnotTicketTests.swift",
    ]
    private static let cloudKitFiles: Set<String> = [
        "Sources/StationCore/Store/CloudKitPrivateDatabase.swift",
        "Tests/StationCoreTests/Store/CloudKitPrivateDatabaseTests.swift",
    ]

    @Test func packageContainsOnlyPortableSourceAndData() throws {
        let entries = try #require(FileManager.default.enumerator(at: Self.packageRoot,
                                                                  includingPropertiesForKeys: [.isSymbolicLinkKey]))
        var violations: [String] = []
        for case let url as URL in entries {
            let path = String(url.path.dropFirst(Self.packageRoot.path.count + 1))
            if Self.ignoredDirectories.contains(path) {
                entries.skipDescendants()
                continue
            }
            let info = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if info.isSymbolicLink == true {
                violations.append("\(path) is a symbolic link")
                continue
            }
            guard info.isDirectory != true, url.lastPathComponent != ".DS_Store" else { continue }
            if let problem = try Self.violation(in: Data(contentsOf: url), at: path) {
                violations.append("\(path): \(problem)")
            }
        }
        #expect(violations.sorted() == [])
    }

    private static func violation(in data: Data, at path: String) throws -> String? {
        let ext = (path as NSString).pathExtension.lowercased()
        guard path == "LICENSE" || path == ".gitignore" || textExtensions.contains(ext),
              let text = String(data: data, encoding: .utf8),
              !text.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) && !"\t\n\r".unicodeScalars.contains($0) })
        else { return "expected a UTF-8 source or data file" }
        if ext == "json" {
            _ = try JSONSerialization.jsonObject(with: data)
        }
        guard path != "Tests/StationCoreTests/PublicBoundaryTests.swift" else { return nil }
        let source = text
        let privateTokens = /(?i:[K]aushAPI|[K]aushKit|[Z]ZZKit|StationPublicUI|StationPublicWidgets|[V]oiceGlowKit|[D]istortionWavesKit|[C]Meshopt|[g]lassbox|[k]aushos|[o]nedragon|[l]abart|[Z]ZZModel|[Z]ZZStore|[Z]ZZRouter)|\b(?:[J]ane|[A]rchive(?!dPlanReceipt(?!\w))|[M]atter)\w*|(?:^|[^\d.])100\.(?:64\b|\d{1,3}\.\d{1,3}\.\d{1,3}\b)/
        if path.contains(privateTokens) || source.contains(privateTokens) { return "private name or address" }
        for run in source.lowercased().matches(of: /[a-z0-9]{8,}/) {
            let letters = Array(run.output.utf8)
            for start in 0...(letters.count - 8) {
                let digest = SHA256.hash(data: letters[start..<(start + 8)])
                if privateWordDigests.contains(where: { digest.elementsEqual($0) }) { return "private word" }
            }
        }
        for match in source.lowercased().matches(of: /[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}/)
        where SHA256.hash(data: Data(match.output.utf8)).elementsEqual(privateEmailDigest) {
            return "private email"
        }
        if path == "Package.swift", source.contains(/\.package\s*\(/) { return "package dependency" }
        if ext == "swift" {
            let imports = source.matches(of: /(?m)^\h*(?:@\w+\h+)*(?:(?:public|package|internal|private|fileprivate)\h+)?import\h+(?:(?:struct|class|enum|func|protocol|typealias|var|let)\h+)?(\w+)/)
            var allowed = ticketImageFiles.contains(path) ? allowedImports.union(ticketImageImports) : allowedImports
            if path == "Sources/StationCore/Store/CloudBackupRecord.swift" { allowed.insert("Compression") }
            if cloudKitFiles.contains(path) { allowed.insert("CloudKit") }
            for imported in imports where !allowed.contains(String(imported.1)) {
                return "unexpected import of \(imported.1)"
            }
        }
        if path.hasPrefix("Sources/StationCore/Bundled/"), ext != "json" {
            return "bundled data must be JSON"
        }
        return nil
    }

    @Test(arguments: ["\u{4b}aushAPI", "\u{4b}aushKit", "\u{5a}ZZKit", "StationPublicUI", "StationPublicWidgets", "\u{56}oiceGlowKit",
                      "\u{44}istortionWavesKit", "\u{43}Meshopt"])
    func findsPrivateImportsAndQualifiedSymbols(module: String) throws {
        #expect(try Self.violation(in: Data("import \(module)".utf8), at: "Sources/Probe.swift") == "private name or address")
        #expect(try Self.violation(in: Data("\(module).value".utf8), at: "Sources/Probe.swift") == "private name or address")
    }

    @Test(arguments: ["\u{67}lassbox", "100.\u{36}4", "\u{6b}aushos", "\u{6f}nedragon", "\u{4f}neDragon", "\u{4a}ane", "\u{41}rchive", "\u{4c}abArt", "\u{4d}atter"])
    func findsPrivateText(value: String) throws {
        let json = try JSONSerialization.data(withJSONObject: ["value": value])
        #expect(try Self.violation(in: json, at: "Sources/probe.json") == "private name or address")
    }

    @Test(arguments: ["public struct ArchivedPlanReceipt {}", "let type = ArchivedPlanReceipt.self"])
    func allowsThePublicPlanReceiptIdentifier(_ source: String) throws {
        let privatePrefix = Data("public struct ArchivedPlanReceiptStore {}".utf8)
        #expect(try Self.violation(in: Data(source.utf8), at: "Sources/Probe.swift") == nil)
        #expect(try Self.violation(in: privatePrefix, at: "Sources/Probe.swift") == "private name or address")
    }

    @Test func cloudKitStaysInsideThePrivateDatabaseBoundary() throws {
        let source = Data("#if canImport(CloudKit)\nimport CloudKit\n#endif".utf8)
        #expect(try Self.violation(in: source, at: "Sources/StationCore/Store/CloudKitPrivateDatabase.swift") == nil)
        #expect(try Self.violation(in: source, at: "Sources/StationCore/Store/CloudKitBackupAdapter.swift")
            == "unexpected import of CloudKit")
    }

    @Test(arguments: ["face.OTF", "face.ttf", "face.ttc", "face.woff", "face.woff2", "art.png", "art.webp", "blob", "blob.txt"])
    func rejectsAssetsThroughoutThePackage(file: String) throws {
        #expect(try Self.violation(in: Data([0, 1]), at: "Tests/Fixtures/\(file)") == "expected a UTF-8 source or data file")
    }

    @Test func permitsImageIOOnlyAtTheTicketCutoutBoundary() throws {
        let source = Data("import ImageIO".utf8)
        #expect(try Self.violation(in: source, at: "Sources/StationCore/Companion/InterKnotTicketCutoutProcessor.swift") == nil)
        #expect(try Self.violation(in: source, at: "Sources/Probe.swift") == "unexpected import of ImageIO")
        #expect(try Self.violation(in: Data("import SwiftUI".utf8),
                                   at: "Sources/StationCore/Companion/InterKnotTicketCutoutProcessor.swift")
                == "unexpected import of SwiftUI")
    }

    private static func bytes(_ hex: String) -> [UInt8] {
        stride(from: 0, to: hex.count, by: 2).map { offset in
            let start = hex.index(hex.startIndex, offsetBy: offset)
            return UInt8(hex[start..<hex.index(start, offsetBy: 2)], radix: 16)!
        }
    }
}

extension PublicBoundaryTests {
    @Test func repositoryContainsOnlyPublicFiles() throws {
        let root = Self.packageRoot.deletingLastPathComponent().deletingLastPathComponent()
        let violations = try RepositoryBoundary.violations(under: root)
        #expect(violations == [])
    }

    @Test func repositoryScanChecksHiddenPathsAndNonSwiftFiles() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let workflows = root.appending(path: ".github/workflows")
        try FileManager.default.createDirectory(at: workflows, withIntermediateDirectories: true)
        try Data("host: \u{67}lassbox.local".utf8).write(to: workflows.appending(path: "ci.yml"))
        try Data("import Foundation".utf8).write(to: root.appending(path: "\u{4b}aushKit.swift"))
        try Data("Archive Plan is a public control".utf8).write(to: root.appending(path: "README.md"))
        try Data("Open \u{41}rchive Settings".utf8).write(to: root.appending(path: "private.md"))

        let violations = try RepositoryBoundary.violations(under: root)
        #expect(violations == [
            ".github/workflows/ci.yml contains a private reference",
            "\u{4b}aushKit.swift contains a private reference",
            "private.md contains a private reference",
        ])
    }
}

private enum RepositoryBoundary {
    private static let ignored = [".git", ".build", ".swiftpm", "build", "DerivedData", "xcuserdata", "__pycache__"]
    private static let privateToken = try! NSRegularExpression(pattern: #"""
        (?ix)
        [K]aushAPI | [K]aushKit | [Z]ZZKit | [L]abArt | [O]neDragon | [G]lassbox | [P]roxyDeck | [K]aushOS
        | [V]oiceGlowKit | [D]istortionWavesKit | [C]Meshopt | [Z]ZZ(?:Model|Store|Router)
        | \b(?:[J]ane|[M]atter)\b | (?-i:\b[J]ane[A-Z]\w* | \b[A]rchive(?!\x20Plan\b)(?:\b|(?!Action\b|InOrganizer\b)[A-Z]\w*))
        | (?<![\d.])100\.64(?:\.\d{1,3}\.\d{1,3})?\b | @[i]llinois\.edu
        """#)
    private static let sounds = ["latch", "pass", "receipt", "resolve", "softError"].map {
        "Packages/StationPublicUI/Sources/StationPublicUI/Bundled/Sounds/\($0).wav"
    }
    private static let welcome = "Packages/StationPublicUI/Sources/StationPublicUI/Bundled/Welcome/"
    private static let images = [
        "Apps/RiduStation/Assets.xcassets/AppIcon.appiconset/AppIcon.png",
        welcome + "Glass.png",
        "agents", "codex", "endgame", "events", "pulls", "riduStation", "today",
    ].map { name in
        name.contains("/") ? name : "Packages/StationPublicUI/Sources/StationPublicUI/Bundled/Wordmarks/\(name).png"
    }
    private static let sitePhotos = ["docs/assets/social.jpg"]
    private static let siteScreens = [
        "today", "top-drawer", "activity", "yixuan-discs", "remielle-discs", "agents", "w-engines", "bangboos", "drive-discs",
    ].map { "docs/assets/screen-\($0).webp" }

    static func violations(under root: URL) throws -> [String] {
        try scan(root, prefix: "").sorted()
    }

    private static func scan(_ folder: URL, prefix: String) throws -> [String] {
        let keys: Set<URLResourceKey> = [.isSymbolicLinkKey, .isDirectoryKey]
        let entries = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))
        var failures: [String] = []
        for url in entries where !ignored.contains(url.lastPathComponent) && url.lastPathComponent != ".DS_Store" {
            let path = prefix + url.lastPathComponent
            let info = try url.resourceValues(forKeys: keys)
            if info.isSymbolicLink == true {
                failures.append("\(path) is a symbolic link")
            } else if matches(path) {
                failures.append("\(path) contains a private reference")
            } else if info.isDirectory == true {
                failures += try scan(url, prefix: path + "/")
            } else if let violation = try contentsViolation(url, path: path) {
                failures.append(violation)
            }
        }
        return failures
    }

    private static func contentsViolation(_ url: URL, path: String) throws -> String? {
        let data = try Data(contentsOf: url)
        if path == "Packages/StationDesignKit/Sources/StationDesignKit/Tektur/Tektur[wdth,wght].ttf" {
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            return digest == "a4c451e5336874811267c2a514efa09bca7bc8cabf32a310f0b44e111eacb933"
                ? nil : "\(path) differs from the approved Tektur font"
        }
        let text: String
        let png = images.contains(path) && data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10])
        let wave = sounds.contains(path) && data.starts(with: "RIFF".utf8) && data.dropFirst(8).starts(with: "WAVEfmt ".utf8)
        let poster = path == welcome + "Poster.jpg" && data.starts(with: [0xff, 0xd8, 0xff])
        let film = path == welcome + "FirstSignal.mp4" && data.dropFirst(4).starts(with: "ftypisom".utf8)
        let photo = sitePhotos.contains(path) && data.starts(with: [0xff, 0xd8, 0xff])
        let screen = siteScreens.contains(path) && data.starts(with: "RIFF".utf8) && data.dropFirst(8).starts(with: "WEBP".utf8)
        let siteFont = path == "docs/assets/tektur.woff2" && data.starts(with: "wOF2".utf8)
        if png || wave || poster || film || photo || screen || siteFont {
            text = String(decoding: data, as: UTF8.self)
        } else if let source = String(data: data, encoding: .utf8), !source.contains("\0") {
            text = source
        } else {
            return "\(path) is an unexpected binary file"
        }
        return matches(text) ? "\(path) contains a private reference" : nil
    }

    private static func matches(_ text: String) -> Bool {
        privateToken.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
}
