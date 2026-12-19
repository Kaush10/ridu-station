import CryptoKit
import Foundation

public struct PublicBoundary: Sendable {
    /// A word kept as its length and the SHA-256 of its lowercase letters.
    public struct HashedWord: Hashable, Sendable {
        public let length: Int
        public let digest: String
        let bytes: [UInt8]

        public init(length: Int, digest: String) {
            self.length = length
            self.digest = digest
            bytes = stride(from: 0, to: digest.count, by: 2).compactMap {
                let start = digest.index(digest.startIndex, offsetBy: $0)
                return UInt8(digest[start..<digest.index(start, offsetBy: 2)], radix: 16)
            }
            precondition(bytes.count == SHA256.byteCount, "\(digest) is not a SHA-256 hex digest")
        }

        public init(_ word: String) {
            self.init(length: word.utf8.count, digest: PublicBoundary.digest(word.lowercased()))
        }
    }

    public static let personalNames = [
        "\u{4b}aushAPI", "\u{4b}aushKit", "\u{5a}ZZKit", "\u{4b}aushOS", "\u{4f}neDragon", "\u{47}lassbox", "\u{5a}ZZModel", "\u{5a}ZZStore", "\u{5a}ZZRouter",
        "\u{4c}abArt",
    ]
    public static let privateEmailDigests: Set<String> = ["78f5a72b30b28528f2cf325cfe06176d7b5fb29109a289bd17b985f12f56bb02"]
    public static let privateWords: Set<HashedWord> = [
        HashedWord(length: 8, digest: "52c279ad597187db0cdc6246fd652bfd0ad9b299bfae17faca29906fe3523a6a"),
    ]
    public static let personalAppPrefixes = ["\u{4a}ane", "\u{41}rchive"]
    public static let fontExtensions: Set<String> = ["ttf", "otf", "ttc", "woff", "woff2"]
    static let textExtensions: Set<String> = ["swift", "metal", "json", "md", "txt", "strings", "stringsdict", "xcstrings", "plist"]
    static let scannedExtensions: Set<String> = ["swift", "metal", "json", "plist", "entitlements"]
    static let conditionFunctions: Set<String> = ["os", "arch", "targetEnvironment", "swift", "compiler", "canImport"]

    public let allowedImports: Set<String>
    /// Binaries allowed under `Sources/`, as paths relative to it.
    public let allowedMedia: Set<String>
    public let emailDigests: Set<String>
    public let words: Set<HashedWord>

    public init(allowedImports: Set<String>, allowedMedia: Set<String> = [], emailDigests: Set<String> = privateEmailDigests,
                words: Set<HashedWord> = privateWords) {
        self.allowedImports = allowedImports
        self.allowedMedia = allowedMedia
        self.emailDigests = emailDigests
        self.words = words
    }

    /// Every rule a source file breaks, one `file:line` line each. Only Swift is code: the import, identifier and
    /// compile-condition rules skip JSON, property lists and entitlements.
    public func violations(in text: String, file: String) -> [String] {
        let isSwift = file.hasSuffix(".swift")
        let code = isSwift ? Self.blankingStringLiterals(text) : ""
        let codeLines = code.split(separator: "\n", omittingEmptySubsequences: false)
        var found: [String] = []
        for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let place = "\(file):\(index + 1)"
            let line = String(line)
            if isSwift, let module = Self.importedModule(line), !allowedImports.contains(module) {
                found.append("\(place) imports \(module)")
            }
            for name in Self.personalNames where line.range(of: name, options: .caseInsensitive) != nil {
                found.append("\(place) mentions \(name)")
            }
            for match in line.matches(of: /[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/)
            where emailDigests.contains(Self.digest(match.output.lowercased())) {
                found.append("\(place) mentions a private email")
            }
            if mentionsPrivateWord(line) {
                found.append("\(place) mentions a private word")
            }
            if line.contains(/\b[M]atter\b/) {
                found.append("\(place) mentions \u{4d}atter")
            }
            for match in line.matches(of: /(?:^|[^0-9.])(100\.\d{1,3}\.\d{1,3}\.\d{1,3})(?!\d)/) {
                found.append("\(place) mentions \(match.1)")
            }
            guard isSwift, index < codeLines.count else { continue }
            let code = String(codeLines[index])
            for match in code.matches(of: /[A-Za-z_][A-Za-z0-9_]*/)
            where Self.personalAppPrefixes.contains(where: { match.output.hasPrefix($0) }) {
                found.append("\(place) mentions \(match.output)")
            }
            for flag in conditionFlags(code) {
                found.append("\(place) compiles on \(flag)")
            }
        }
        return found
    }

    /// Every Swift, JSON, property list and entitlements file under `Sources/`, checked.
    public func sourceViolations(packageRoot: URL) throws -> [String] {
        try violations(under: packageRoot.appending(path: "Sources"))
    }

    /// Every Swift, JSON, property list and entitlements file under `folder`, checked, as paths relative to it.
    public func violations(under folder: URL) throws -> [String] {
        try Self.files(under: folder).filter { Self.scannedExtensions.contains($0.url.pathExtension) }.flatMap {
            violations(in: try String(contentsOf: $0.url, encoding: .utf8), file: $0.path)
        }
    }

    /// Font files anywhere in the package but its build folder.
    public func fontFiles(packageRoot: URL) throws -> [String] {
        try Self.files(under: packageRoot, skipping: [".build"]).map(\.path).filter {
            Self.fontExtensions.contains(($0 as NSString).pathExtension.lowercased())
        }
    }

    /// Binaries under `Sources/` that are not on the media allowlist, as paths relative to `Sources/`. Finder's
    /// `.DS_Store` is not one.
    public func unlistedMedia(packageRoot: URL) throws -> [String] {
        try Self.files(under: packageRoot.appending(path: "Sources")).map(\.path).filter {
            !$0.hasSuffix(".DS_Store") && !Self.textExtensions.contains(($0 as NSString).pathExtension.lowercased())
                && !allowedMedia.contains($0)
        }
    }

    public static func digest(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func mentionsPrivateWord(_ line: String) -> Bool {
        for run in line.lowercased().matches(of: /[a-z]+/) {
            let letters = Array(run.output.utf8)
            for word in words where letters.count >= word.length {
                for start in 0...(letters.count - word.length)
                where SHA256.hash(data: letters[start..<(start + word.length)]).elementsEqual(word.bytes) {
                    return true
                }
            }
        }
        return false
    }

    private func conditionFlags(_ code: String) -> [String] {
        let words = code.split(whereSeparator: \.isWhitespace)
        guard let directive = words.first, directive == "#if" || directive == "#elseif" else { return [] }
        guard let start = code.range(of: directive) else { return [] }
        var condition = String(code[start.upperBound...])
        if let comment = condition.range(of: "//") { condition = String(condition[..<comment.lowerBound]) }
        if condition.wholeMatch(of: /\s*DEBUG\s*\|\|\s*TESTFLIGHT\s*/) != nil { return [] }
        var flags: [String] = []
        for call in condition.matches(of: /([A-Za-z_][A-Za-z0-9_]*)\s*\(([^)]*)\)/)
        where Self.conditionFunctions.contains(String(call.1)) {
            let argument = call.2.trimmingCharacters(in: .whitespaces)
            if call.1 == "canImport", !allowedImports.contains(argument) { flags.append("canImport(\(argument))") }
        }
        condition.replace(/([A-Za-z_][A-Za-z0-9_]*)\s*\(([^)]*)\)/) { call in
            Self.conditionFunctions.contains(String(call.1)) ? "" : String(call.0)
        }
        flags += condition.matches(of: /[A-Za-z_][A-Za-z0-9_]*/).map { String($0.output) }
            .filter { $0 != "DEBUG" && $0 != "RIDU_PAID_PASS" && $0 != "RIDU_LOCAL_ICONS" }
        return flags
    }

    static func importedModule(_ line: String) -> String? {
        let words = line.split(whereSeparator: \.isWhitespace).filter { !$0.hasPrefix("@") }
        guard words.count >= 2, words[0] == "import" else { return nil }
        let target = words.count >= 3 && ["struct", "class", "enum", "func", "protocol", "typealias", "var", "let"]
            .contains(String(words[1])) ? words[2] : words[1]
        return String(target.split(separator: ".").first ?? target)
    }

    static func blankingStringLiterals(_ text: String) -> String {
        enum Context {
            case code(parentheses: Int)
            case string(multiline: Bool, hashes: Int)
        }
        let scalars = Array(text.unicodeScalars)
        var output = String.UnicodeScalarView()
        var stack: [Context] = [.code(parentheses: 0)]
        var index = 0

        func at(_ offset: Int) -> Unicode.Scalar? { index + offset < scalars.count ? scalars[index + offset] : nil }
        func hashes(from offset: Int) -> Int {
            var count = 0
            while at(offset + count) == "#" { count += 1 }
            return count
        }
        func copy(_ count: Int) {
            for _ in 0..<count where index < scalars.count {
                output.append(scalars[index])
                index += 1
            }
        }
        func blank(_ count: Int) {
            for _ in 0..<count where index < scalars.count {
                output.append(scalars[index] == "\n" ? "\n" : " ")
                index += 1
            }
        }

        while index < scalars.count {
            switch stack[stack.count - 1] {
            case .code(let parentheses):
                let scalar = scalars[index]
                if scalar == "/", at(1) == "/" {
                    while index < scalars.count, scalars[index] != "\n" { copy(1) }
                } else if scalar == "/", at(1) == "*" {
                    var depth = 0
                    repeat {
                        if at(0) == "/", at(1) == "*" { depth += 1; copy(2) }
                        else if at(0) == "*", at(1) == "/" { depth -= 1; copy(2) }
                        else { copy(1) }
                    } while depth > 0 && index < scalars.count
                } else if scalar == "#" || scalar == "\"" {
                    let count = hashes(from: 0)
                    guard at(count) == "\"" else { copy(max(count, 1)); continue }
                    let multiline = at(count + 1) == "\"" && at(count + 2) == "\""
                    copy(count + (multiline ? 3 : 1))
                    stack.append(.string(multiline: multiline, hashes: count))
                } else if scalar == "(" {
                    stack[stack.count - 1] = .code(parentheses: parentheses + 1)
                    copy(1)
                } else if scalar == ")" {
                    if parentheses == 0, stack.count > 1 { stack.removeLast() }
                    else { stack[stack.count - 1] = .code(parentheses: max(0, parentheses - 1)) }
                    copy(1)
                } else {
                    copy(1)
                }
            case .string(let multiline, let count):
                let scalar = scalars[index]
                if scalar == "\\", hashes(from: 1) == count {
                    if at(count + 1) == "(" {
                        copy(count + 2)
                        stack.append(.code(parentheses: 0))
                    } else {
                        blank(count + 2)
                    }
                } else if scalar == "\"", multiline ? (at(1) == "\"" && at(2) == "\"") : true,
                          hashes(from: multiline ? 3 : 1) >= count {
                    copy((multiline ? 3 : 1) + count)
                    stack.removeLast()
                } else if scalar == "\n", !multiline {
                    stack.removeLast()
                    copy(1)
                } else {
                    blank(1)
                }
            }
        }
        return String(output)
    }

    private static func files(under root: URL, skipping skipped: Set<String> = []) throws -> [(url: URL, path: String)] {
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey])
        else { return [] }
        let base = root.standardizedFileURL.path + "/"
        var found: [(url: URL, path: String)] = []
        for case let url as URL in enumerator {
            let path = String(url.standardizedFileURL.path.dropFirst(base.count))
            if skipped.contains(path) {
                enumerator.skipDescendants()
            } else if try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
                found.append((url: url, path: path))
            }
        }
        return found
    }
}
