import CryptoKit
import Foundation
import Testing

struct PublicBoundaryTests {
    nonisolated static let packageRoot = URL(filePath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    private static let textExtensions: Set<String> = ["swift", "metal", "json", "md", "txt", "plist", "entitlements", "yml", "yaml"]
    private static let ignoredDirectories: Set<String> = [".build", ".git", ".swiftpm"]
    private static let privateWordDigests = [
        bytes("52c279ad597187db0cdc6246fd652bfd0ad9b299bfae17faca29906fe3523a6a"),
        bytes("8b0506e1488366c8a14e2e9a5a1a4e800476f7d01a7cba81481721b7339f15b8"),
    ]
    private static let privateEmailDigest = bytes("78f5a72b30b28528f2cf325cfe06176d7b5fb29109a289bd17b985f12f56bb02")

    private static let allowedImports: Set<String> = ["CoreGraphics", "CoreMotion", "CoreText", "CryptoKit", "Foundation",
                                                      "ImageIO", "Network", "PackageDescription", "QuartzCore",
                                                      "StationDesignKit", "SwiftUI", "Synchronization", "Testing", "UIKit",
                                                      "os"]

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
        if path == "Sources/StationDesignKit/Tektur/Tektur[wdth,wght].ttf", data.starts(with: [0, 1, 0, 0]) {
            return nil
        }
        let ext = (path as NSString).pathExtension.lowercased()
        guard path == "LICENSE" || path == ".gitignore" || textExtensions.contains(ext),
              let text = String(data: data, encoding: .utf8),
              !text.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) && !"\t\n\r".unicodeScalars.contains($0) })
        else { return "expected a UTF-8 source or data file" }
        if ext == "json" {
            _ = try JSONSerialization.jsonObject(with: data)
        }
        // This test defines the denylist and uses it in its probes.
        guard path != "Tests/StationDesignKitTests/PublicBoundaryTests.swift" else { return nil }
        let privateTokens = /(?i:[K]aushAPI|[K]aushKit|[Z]ZZKit|StationCore|StationPublicUI|StationPublicWidgets|[V]oiceGlowKit|[D]istortionWavesKit|[C]Meshopt|[g]lassbox|[k]aushos|[o]nedragon|[l]abart|[Z]ZZModel|[Z]ZZStore|[Z]ZZRouter)|\b(?:[J]ane|[A]rchive|[M]atter)\w*|(?:^|[^\d.])100\.(?:64\b|\d{1,3}\.\d{1,3}\.\d{1,3}\b)/
        if path.contains(privateTokens) || text.contains(privateTokens) { return "private name or address" }
        for run in text.lowercased().matches(of: /[a-z0-9]{8,}/) {
            let letters = Array(run.output.utf8)
            for start in 0...(letters.count - 8) {
                let digest = SHA256.hash(data: letters[start..<(start + 8)])
                if privateWordDigests.contains(where: { digest.elementsEqual($0) }) { return "private word" }
            }
        }
        for match in text.lowercased().matches(of: /[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}/)
        where SHA256.hash(data: Data(match.output.utf8)).elementsEqual(privateEmailDigest) {
            return "private email"
        }
        if path == "Package.swift", text.contains(/\.package\s*\(/) { return "package dependency" }
        if ext == "swift" {
            for match in text.matches(of: /(?m)^\h*(?:@\w+\h+)*(?:(?:public|package|internal|private|fileprivate)\h+)?import\h+(?:(?:struct|class|enum|func|protocol|typealias|var|let)\h+)?(\w+)/)
            where !allowedImports.contains(String(match.1)) {
                return "unexpected import of \(match.1)"
            }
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

    @Test(arguments: ["face.OTF", "face.ttf", "face.ttc", "face.woff", "face.woff2", "art.png", "art.webp", "blob", "blob.txt"])
    func rejectsAssetsThroughoutThePackage(file: String) throws {
        #expect(try Self.violation(in: Data([0, 1]), at: "Tests/Fixtures/\(file)") == "expected a UTF-8 source or data file")
    }

    private static func bytes(_ hex: String) -> [UInt8] {
        stride(from: 0, to: hex.count, by: 2).map { offset in
            let start = hex.index(hex.startIndex, offsetBy: offset)
            return UInt8(hex[start..<hex.index(start, offsetBy: 2)], radix: 16)!
        }
    }
}
