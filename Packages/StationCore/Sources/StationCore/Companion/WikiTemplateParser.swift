import Foundation

public struct StructuredMechanic: Hashable, Codable, Sendable {
    public enum Summary: Hashable, Sendable {
        case triggerAndPayoff(trigger: String, payoff: String)
        case body(String)
    }

    public struct Span: Hashable, Codable, Sendable {
        public enum Style: String, Codable, Sendable {
            case plain
            case highlighted
        }

        public enum Kind: String, Codable, Sendable {
            case plain, variable, fixed, keyword
        }

        public let text: String
        public let style: Style
        private let semanticKind: Kind?
        public let variableIndex: Int?

        public var kind: Kind { semanticKind ?? (style == .highlighted ? .keyword : .plain) }

        public init(text: String, style: Style) {
            self.text = text
            self.style = style
            semanticKind = nil
            variableIndex = nil
        }

        init(text: String, style: Style, kind: Kind, variableIndex: Int? = nil) {
            self.text = text
            self.style = style
            semanticKind = kind == .variable || kind == .fixed ? kind : nil
            self.variableIndex = variableIndex
        }
    }

    public struct Paragraph: Hashable, Codable, Sendable {
        public let spans: [Span]

        public init(spans: [Span]) {
            self.spans = spans
        }

        public var text: String { spans.map(\.text).joined() }
    }

    public let paragraphs: [Paragraph]

    public init(paragraphs: [Paragraph]) {
        self.paragraphs = paragraphs
    }

    public var spans: [Span] { paragraphs.flatMap(\.spans) }
    public var text: String { paragraphs.map(\.text).joined(separator: "\n\n") }

    public var continuation: Self? {
        guard paragraphs.count > 1 else { return nil }
        return Self(paragraphs: Array(paragraphs.dropFirst()))
    }

    public var summary: Summary {
        let body = text
        guard paragraphs.count == 1, !body.contains(";"), !body.contains(/[.!?]\s+\S/) else { return .body(body) }
        if let clauses = body.wholeMatch(of: /((?i:when|whenever|after|if|once|upon|each time)\s+.+?),\s+(\S.*)/),
           !clauses.2.contains(/,\s/) {
            return .triggerAndPayoff(trigger: String(clauses.1), payoff: String(clauses.2))
        }
        if let clauses = body.wholeMatch(of: /((?i:break|counter|disable|dodge|interrupt|parry|shatter|strike|use)\s+.+?)\s+to\s+(\p{L}.*)/),
           !clauses.1.contains(/,\s/) {
            return .triggerAndPayoff(trigger: String(clauses.1), payoff: String(clauses.2))
        }
        if let clauses = body.wholeMatch(of: /((?i:(?:successfully\s+)?\p{L}+ing)\s+.+?)\s+((?:grants|earns|awards)\s+\S.*)/),
           !clauses.1.lowercased().hasPrefix("during "), !clauses.1.contains(/,\s/) {
            return .triggerAndPayoff(trigger: String(clauses.1), payoff: String(clauses.2))
        }
        return .body(body)
    }
}

public enum WikiTemplateParser {
    public struct Template: Hashable, Sendable {
        public let name: String
        public let parameters: [String: String]

        public subscript(_ name: String) -> String? { parameters[WikiTemplateParser.key(name)] }
        public subscript(_ position: Int) -> String? { parameters[String(position)] }
    }

    public static func templates(in markup: String, named name: String) -> [Template] {
        let targetKey = key(name)
        if isPureASCII(markup), isPureASCII(targetKey) {
            let bytes = withoutCommentsBytes(Array(markup.utf8))
            let document = ASCIIDocument(bytes: bytes)
            let targetBytes = Array(targetKey.utf8)
            var result: [Template] = []
            for group in document.groups where group.kind == .template {
                guard let first = group.fields.first,
                      document.equalsNormalizedKey(first.range, targetBytes) else { continue }
                let title = document.text(first.range)
                var parameters: [String: String] = [:]
                parameters.reserveCapacity(max(0, group.fields.count - 1))
                var nextPosition = 1
                for field in group.fields.dropFirst() {
                    if let equal = field.equal {
                        let paramName = document.normalizedKey(field.range.lowerBound..<equal)
                        parameters[paramName] = document.text((equal + 1)..<field.range.upperBound)
                    } else {
                        parameters[String(nextPosition)] = document.text(field.range)
                        nextPosition += 1
                    }
                }
                result.append(Template(name: title, parameters: parameters))
            }
            return result
        }
        let stripped = withoutComments(markup)
        let document = Document(stripped)
        return document.groups.keys.sorted().compactMap { index in
            guard let group = document.groups[index], group.kind == .template, let field = group.fields.first else { return nil }
            let title = document.text(field.range)
            guard key(title) == targetKey else { return nil }
            var parameters: [String: String] = [:]
            var nextPosition = 1
            for field in group.fields.dropFirst() {
                if let equal = field.equal {
                    let name = key(document.text(field.range.lowerBound..<equal))
                    parameters[name] = document.text((equal + 1)..<field.range.upperBound)
                } else {
                    parameters[String(nextPosition)] = document.text(field.range)
                    nextPosition += 1
                }
            }
            return Template(name: title, parameters: parameters)
        }
    }

    public static func structured(_ markup: String) -> StructuredMechanic {
        structured(markup, variables: nil)
    }

    static func structured(_ markup: String, variables: [Int: String]?) -> StructuredMechanic {
        let source: String
        if variables != nil, markup.contains("(var") {
            let mutable = NSMutableString(string: markup)
            let count = varPercentRegex.replaceMatches(
                in: mutable, options: [],
                range: NSRange(location: 0, length: mutable.length),
                withTemplate: "$1%$2"
            )
            source = count > 0 ? (mutable as String) : markup
        } else {
            source = markup
        }
        var builder = ParagraphBuilder(variables: variables)
        if isPureASCII(source) {
            let cleanedBytes = cleanedASCIIBytes(source)
            let document = ASCIIDocument(bytes: cleanedBytes)
            document.render(0..<document.bytes.count, highlighted: false, depth: 0, into: &builder)
        } else {
            let cleanedMarkup = cleaned(source)
            if isPureASCII(cleanedMarkup) {
                let document = ASCIIDocument(bytes: Array(cleanedMarkup.utf8))
                document.render(0..<document.bytes.count, highlighted: false, depth: 0, into: &builder)
            } else {
                let document = Document(cleanedMarkup)
                document.render(0..<document.characters.count, highlighted: false, depth: 0, into: &builder)
            }
        }
        builder.finishParagraph()
        return StructuredMechanic(paragraphs: builder.paragraphs)
    }

    @inline(__always)
    private static func isPureASCII(_ text: String) -> Bool {
        for b in text.utf8 where b >= 0x80 { return false }
        return true
    }

    private static let varPercentRegex = try! NSRegularExpression(pattern: #"(\(var[1-9][0-9]*\))(\}\})%"#)
    private static let stripHeadingsTablesRegex = try! NSRegularExpression(pattern: #"(?im)^\h*(?:={2,}\h*(.*?)\h*={2,}|\{\|[^\n]*|\|\}|\|[-+][^\n]*)\h*$"#)
    private static let stripListPrefixRegex = try! NSRegularExpression(pattern: #"(?m)^(\h*)[*#;:]+\h+"#)
    private static let externalLinkRegex = try! NSRegularExpression(pattern: #"\[https?://[^\s\]]+(?:\s+([^\]]+))?\]"#)

    private static let unicodeTokens = tokenRegex(unicode: true)

    private static func tokenRegex(unicode: Bool) -> NSRegularExpression {
        // A digit can carry combining marks (for example a keycap) in the same grapheme.
        let digits = unicode ? #"(?:(?=\d)\X)+"# : #"\d+"#
        let number = #"\#(digits)(?:[,.]\#(digits))*"#
        return try! NSRegularExpression(
            pattern: #"\(var([1-9][0-9]*)\)(%(?!\p{M}))?|\b(\#(number)(?:/\#(number))*(?:%(?!\p{M})|s\b|\h+Performance Points\b)?)(?![\p{L}\d])"#,
            options: unicode ? .useUnicodeWordBoundaries : []
        )
    }

    private static func key(_ text: String) -> String {
        if let outer = text.utf8.withContiguousStorageIfAvailable({ buf -> String? in
            guard let ptr = buf.baseAddress else { return "" }
            var start = 0
            var end = buf.count
            var needsTransform = false
            while start < end {
                let b = ptr[start]
                if b >= 0x80 { return nil }
                if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D || b == 0x0B || b == 0x0C || b == 0x5F {
                    start &+= 1
                } else {
                    break
                }
            }
            while end > start {
                let b = ptr[end &- 1]
                if b >= 0x80 { return nil }
                if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D || b == 0x0B || b == 0x0C || b == 0x5F {
                    end &-= 1
                } else {
                    break
                }
            }
            guard start < end else { return "" }
            var i = start
            while i < end {
                let b = ptr[i]
                if b >= 0x80 { return nil }
                if (b >= 0x41 && b <= 0x5A) || b == 0x5F { needsTransform = true }
                i &+= 1
            }
            if !needsTransform && start == 0 && end == buf.count { return text }
            let count = end &- start
            return String(unsafeUninitializedCapacity: count) { out in
                var k = 0
                while k < count {
                    let b = ptr[start &+ k]
                    if b >= 0x41 && b <= 0x5A {
                        out[k] = b &+ 32
                    } else if b == 0x5F {
                        out[k] = 0x20
                    } else {
                        out[k] = b
                    }
                    k &+= 1
                }
                return count
            }
        }), let fast = outer {
            return fast
        }
        return text.replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func scanCleanTriggersBytes(_ ptr: UnsafePointer<UInt8>, _ n: Int)
        -> (hasLT: Bool, hasHeadingOrTable: Bool, hasListPrefix: Bool, hasHTTPBracket: Bool) {
        var hasLT = false
        var hasHeadingOrTable = false
        var hasListPrefix = false
        var hasListCharAnywhere = false
        var hasHTTPBracket = false
        var atLineStart = true
        var i = 0
        while i < n {
            let b = ptr[i]
            if b == 0x0A || b == 0x0D {
                atLineStart = true
                i &+= 1
                continue
            }
            if b == 0x3C { hasLT = true }
            if b == 0x5B && i &+ 1 < n && ptr[i &+ 1] == 0x68 { hasHTTPBracket = true }
            if b == 0x2A || b == 0x23 || b == 0x3B || b == 0x3A { hasListCharAnywhere = true }
            if atLineStart {
                if b == 0x20 || b == 0x09 {
                    i &+= 1
                    continue
                }
                atLineStart = false
                if b >= 0x80 {
                    hasHeadingOrTable = true
                    hasListPrefix = true
                } else if b == 0x2A || b == 0x23 || b == 0x3B || b == 0x3A {
                    hasListPrefix = true
                } else if b == 0x3D && i &+ 1 < n && ptr[i &+ 1] == 0x3D {
                    hasHeadingOrTable = true
                } else if b == 0x7B && i &+ 1 < n && ptr[i &+ 1] == 0x7C {
                    hasHeadingOrTable = true
                } else if b == 0x7C && i &+ 1 < n {
                    let next = ptr[i &+ 1]
                    if next == 0x7D || next == 0x2D || next == 0x2B { hasHeadingOrTable = true }
                }
            } else if b >= 0x80 {
                atLineStart = true
            }
            i &+= 1
        }
        if hasHeadingOrTable && hasListCharAnywhere { hasListPrefix = true }
        return (hasLT, hasHeadingOrTable, hasListPrefix, hasHTTPBracket)
    }

    private static func scanCleanTriggers(_ text: String) -> (hasLT: Bool, hasHeadingOrTable: Bool, hasListPrefix: Bool, hasHTTPBracket: Bool) {
        let fast = text.utf8.withContiguousStorageIfAvailable { buf -> (Bool, Bool, Bool, Bool) in
            guard let ptr = buf.baseAddress else { return (false, false, false, false) }
            return scanCleanTriggersBytes(ptr, buf.count)
        }
        if let fast { return fast }
        return (true, true, true, true)
    }

    private static func cleanedASCIIBytes(_ markup: String) -> [UInt8] {
        var bytes = withoutExtraEffectDefinitionsBytes(withoutCommentsBytes(Array(markup.utf8)))
        guard !bytes.isEmpty else { return bytes }
        var (hasLT, needHeading, needList, hasHTTPBracket) = bytes.withUnsafeBufferPointer { buf in
            guard let ptr = buf.baseAddress else { return (false, false, false, false) }
            return scanCleanTriggersBytes(ptr, buf.count)
        }
        guard hasLT || needHeading || needList || hasHTTPBracket else { return bytes }

        var blocksModified = false
        if hasLT {
            let (afterBlocks, changed) = stripHTMLBlocksBytes(bytes)
            bytes = afterBlocks
            blocksModified = changed
        }

        if blocksModified {
            let rescan = bytes.withUnsafeBufferPointer { buf -> (Bool, Bool, Bool, Bool) in
                guard let ptr = buf.baseAddress else { return (false, false, false, false) }
                return scanCleanTriggersBytes(ptr, buf.count)
            }
            needHeading = rescan.1
            needList = rescan.2
            hasHTTPBracket = rescan.3
        }

        if needHeading || needList {
            let mutable = NSMutableString(string: String(decoding: bytes, as: UTF8.self))
            var modified = false
            @inline(__always)
            func apply(_ regex: NSRegularExpression, _ template: String) {
                let count = regex.replaceMatches(
                    in: mutable, options: [],
                    range: NSRange(location: 0, length: mutable.length),
                    withTemplate: template
                )
                if count > 0 { modified = true }
            }
            if needHeading { apply(stripHeadingsTablesRegex, "$1") }
            if needList { apply(stripListPrefixRegex, "$1") }
            if modified { bytes = Array((mutable as String).utf8) }
        }

        if hasLT {
            let (afterInline, _) = stripInlineHTMLBytes(bytes)
            bytes = afterInline
        }

        if hasHTTPBracket {
            let mutable = NSMutableString(string: String(decoding: bytes, as: UTF8.self))
            let count = externalLinkRegex.replaceMatches(
                in: mutable, options: [],
                range: NSRange(location: 0, length: mutable.length),
                withTemplate: "$1"
            )
            if count > 0 { bytes = Array((mutable as String).utf8) }
        }

        return bytes
    }

    private static func cleaned(_ markup: String) -> String {
        let base = withoutExtraEffectDefinitions(withoutComments(markup))
        guard !base.isEmpty else { return base }
        var (hasLT, needHeading, needList, hasHTTPBracket) = scanCleanTriggers(base)
        guard hasLT || needHeading || needList || hasHTTPBracket else { return base }

        var current = base
        var blocksModified = false
        if hasLT {
            let (afterBlocks, changed) = stripHTMLBlocksFast(current)
            current = afterBlocks
            blocksModified = changed
        }

        if blocksModified {
            let rescan = scanCleanTriggers(current)
            needHeading = rescan.hasHeadingOrTable
            needList = rescan.hasListPrefix
            hasHTTPBracket = rescan.hasHTTPBracket
        }

        if needHeading || needList {
            let mutable = NSMutableString(string: current)
            var modified = false
            @inline(__always)
            func apply(_ regex: NSRegularExpression, _ template: String) {
                let count = regex.replaceMatches(
                    in: mutable, options: [],
                    range: NSRange(location: 0, length: mutable.length),
                    withTemplate: template
                )
                if count > 0 { modified = true }
            }
            if needHeading { apply(stripHeadingsTablesRegex, "$1") }
            if needList { apply(stripListPrefixRegex, "$1") }
            if modified { current = mutable as String }
        }

        if hasLT {
            let (afterInline, _) = stripInlineHTMLFast(current)
            current = afterInline
        }

        if hasHTTPBracket {
            let mutable = NSMutableString(string: current)
            let count = externalLinkRegex.replaceMatches(
                in: mutable, options: [],
                range: NSRange(location: 0, length: mutable.length),
                withTemplate: "$1"
            )
            if count > 0 { current = mutable as String }
        }

        return current
    }

    private static func stripHTMLBlocksFast(_ text: String) -> (String, Bool) {
        let (out, modified) = stripHTMLBlocksBytes(Array(text.utf8))
        return modified ? (String(decoding: out, as: UTF8.self), true) : (text, false)
    }

    private static func stripHTMLBlocksBytes(_ utf8: [UInt8]) -> ([UInt8], Bool) {
        let n = utf8.count
        var out: [UInt8] = []
        var i = 0
        var copyStart = 0
        var modified = false

        @inline(__always) func lower(_ b: UInt8) -> UInt8 {
            (b >= 0x41 && b <= 0x5A) ? (b &+ 32) : b
        }

        @inline(__always) func isAlpha(_ b: UInt8) -> Bool {
            (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A)
        }

        @inline(__always) func isWord(_ b: UInt8) -> Bool {
            isAlpha(b) || (b >= 0x30 && b <= 0x39) || b == 0x5F
        }

        @inline(__always) func isSpace(_ b: UInt8) -> Bool {
            b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D || b == 0x0B || b == 0x0C
        }

        @inline(__always) func matchTagName(_ pos: Int, _ expected: StaticString) -> Bool {
            let len = expected.utf8CodeUnitCount
            guard pos &+ len <= n else { return false }
            let exp = expected.utf8Start
            var k = 0
            while k < len {
                if lower(utf8[pos &+ k]) != exp[k] { return false }
                k &+= 1
            }
            return true
        }

        func findCloseBlock(_ searchFrom: Int, _ tagName: StaticString) -> Int? {
            let tLen = tagName.utf8CodeUnitCount
            var p = searchFrom
            while p &+ 3 &+ tLen <= n {
                if utf8[p] == 0x3C && utf8[p &+ 1] == 0x2F && matchTagName(p &+ 2, tagName) {
                    var q = p &+ 2 &+ tLen
                    while q < n && isSpace(utf8[q]) { q &+= 1 }
                    if q < n && utf8[q] == 0x3E {
                        return q &+ 1
                    }
                }
                p &+= 1
            }
            return nil
        }

        while i < n {
            guard utf8[i] == 0x3C else { i &+= 1; continue }
            guard i &+ 1 < n else { break }
            let next = lower(utf8[i &+ 1])
            guard next == 0x72 || next == 0x73 || next == 0x67 else { i &+= 1; continue }
            var gt = i &+ 2
            while gt < n && utf8[gt] != 0x3E { gt &+= 1 }
            guard gt < n else { i &+= 1; continue }

            let blockTag: StaticString? =
                (matchTagName(i &+ 1, "ref") && (i &+ 4 == gt || !isWord(utf8[i &+ 4]))) ? "ref" :
                (matchTagName(i &+ 1, "script") && (i &+ 7 == gt || !isWord(utf8[i &+ 7]))) ? "script" :
                (matchTagName(i &+ 1, "style") && (i &+ 6 == gt || !isWord(utf8[i &+ 6]))) ? "style" :
                (matchTagName(i &+ 1, "gallery") && (i &+ 8 == gt || !isWord(utf8[i &+ 8]))) ? "gallery" : nil
            guard let blockTag else { i &+= 1; continue }

            let selfClosing = gt > i &+ 1 && utf8[gt &- 1] == 0x2F
            let endAfter: Int? = selfClosing ? (gt &+ 1) : findCloseBlock(gt &+ 1, blockTag)
            if let endAfter {
                if !modified { out.reserveCapacity(n); modified = true }
                if copyStart < i { out.append(contentsOf: utf8[copyStart..<i]) }
                i = endAfter
                copyStart = i
            } else {
                i &+= 1
            }
        }
        guard modified else { return (utf8, false) }
        if copyStart < n { out.append(contentsOf: utf8[copyStart..<n]) }
        return (out, true)
    }

    private static func stripInlineHTMLFast(_ text: String) -> (String, Bool) {
        let (out, modified) = stripInlineHTMLBytes(Array(text.utf8))
        return modified ? (String(decoding: out, as: UTF8.self), true) : (text, false)
    }

    private static func stripInlineHTMLBytes(_ utf8: [UInt8]) -> ([UInt8], Bool) {
        let n = utf8.count
        var out: [UInt8] = []
        var i = 0
        var copyStart = 0
        var modified = false

        @inline(__always) func lower(_ b: UInt8) -> UInt8 {
            (b >= 0x41 && b <= 0x5A) ? (b &+ 32) : b
        }

        @inline(__always) func isAlpha(_ b: UInt8) -> Bool {
            (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A)
        }

        @inline(__always) func isSpace(_ b: UInt8) -> Bool {
            b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D || b == 0x0B || b == 0x0C
        }

        @inline(__always) func matchTagName(_ pos: Int, _ expected: StaticString) -> Bool {
            let len = expected.utf8CodeUnitCount
            guard pos &+ len <= n else { return false }
            let exp = expected.utf8Start
            var k = 0
            while k < len {
                if lower(utf8[pos &+ k]) != exp[k] { return false }
                k &+= 1
            }
            return true
        }

        while i < n {
            guard utf8[i] == 0x3C else { i &+= 1; continue }
            guard i &+ 1 < n else { break }
            let next = utf8[i &+ 1]
            guard isAlpha(next) || next == 0x2F else { i &+= 1; continue }
            var gt = i &+ 2
            while gt < n && utf8[gt] != 0x3E { gt &+= 1 }
            guard gt < n else { i &+= 1; continue }

            let isClosing = next == 0x2F
            let nameStart = isClosing ? (i &+ 2) : (i &+ 1)
            var nameEnd = nameStart
            while nameEnd < gt && isAlpha(utf8[nameEnd]) { nameEnd &+= 1 }
            let nameLen = nameEnd &- nameStart
            var rest = nameEnd
            while rest < gt && isSpace(utf8[rest]) { rest &+= 1 }

            let repKind: UInt8
            if rest == gt && ((nameLen == 1 && lower(utf8[nameStart]) == 0x62)
                              || (nameLen == 6 && matchTagName(nameStart, "strong"))) {
                repKind = 1
            } else if !isClosing && nameLen == 2 && matchTagName(nameStart, "br")
                && (rest == gt || (utf8[rest] == 0x2F && rest &+ 1 == gt)) {
                repKind = 2
            } else if isClosing && rest == gt
                && ((nameLen == 1 && lower(utf8[nameStart]) == 0x70)
                    || (nameLen == 2 && matchTagName(nameStart, "li"))
                    || (nameLen == 3 && matchTagName(nameStart, "div"))) {
                repKind = 2
            } else {
                repKind = 0
            }

            if !modified { out.reserveCapacity(n); modified = true }
            if copyStart < i { out.append(contentsOf: utf8[copyStart..<i]) }
            if repKind == 1 {
                out.append(0x27); out.append(0x27); out.append(0x27)
            } else if repKind == 2 {
                out.append(0x0A); out.append(0x0A)
            }
            i = gt &+ 1
            copyStart = i
        }
        guard modified else { return (utf8, false) }
        if copyStart < n { out.append(contentsOf: utf8[copyStart..<n]) }
        return (out, true)
    }

    private static func withoutCommentsBytes(_ bytes: [UInt8]) -> [UInt8] {
        let n = bytes.count
        guard n >= 4 else { return bytes }
        return bytes.withUnsafeBufferPointer { buf in
            guard let ptr = buf.baseAddress else { return bytes }
            var i = 0
            var firstOpen = -1
            while i &+ 3 < n {
                if ptr[i] == 0x3C && ptr[i &+ 1] == 0x21 && ptr[i &+ 2] == 0x2D && ptr[i &+ 3] == 0x2D {
                    firstOpen = i
                    break
                }
                i &+= 1
            }
            guard firstOpen >= 0 else { return bytes }
            var out: [UInt8] = []
            out.reserveCapacity(n)
            var copyStart = 0
            var open = firstOpen
            while open >= 0 {
                if open > copyStart {
                    out.append(contentsOf: UnsafeBufferPointer(start: ptr + copyStart, count: open &- copyStart))
                }
                var scan = open &+ 4
                var closeEnd = -1
                while scan &+ 2 < n {
                    if ptr[scan] == 0x2D && ptr[scan &+ 1] == 0x2D && ptr[scan &+ 2] == 0x3E {
                        closeEnd = scan &+ 3
                        break
                    }
                    scan &+= 1
                }
                guard closeEnd >= 0 else {
                    copyStart = n
                    break
                }
                copyStart = closeEnd
                open = -1
                var next = copyStart
                while next &+ 3 < n {
                    if ptr[next] == 0x3C && ptr[next &+ 1] == 0x21 && ptr[next &+ 2] == 0x2D && ptr[next &+ 3] == 0x2D {
                        open = next
                        break
                    }
                    next &+= 1
                }
            }
            if copyStart < n {
                out.append(contentsOf: UnsafeBufferPointer(start: ptr + copyStart, count: n &- copyStart))
            }
            return out
        }
    }

    private static func withoutComments(_ markup: String) -> String {
        if let fast = markup.utf8.withContiguousStorageIfAvailable({ buf -> String in
            guard let ptr = buf.baseAddress else { return markup }
            let n = buf.count
            guard n >= 4 else { return markup }
            var i = 0
            var firstOpen = -1
            while i &+ 3 < n {
                if ptr[i] == 0x3C && ptr[i &+ 1] == 0x21 && ptr[i &+ 2] == 0x2D && ptr[i &+ 3] == 0x2D {
                    firstOpen = i
                    break
                }
                i &+= 1
            }
            guard firstOpen >= 0 else { return markup }
            var out: [UInt8] = []
            out.reserveCapacity(n)
            var copyStart = 0
            var open = firstOpen
            while open >= 0 {
                if open > copyStart {
                    out.append(contentsOf: UnsafeBufferPointer(start: ptr + copyStart, count: open &- copyStart))
                }
                var scan = open &+ 4
                var closeEnd = -1
                while scan &+ 2 < n {
                    if ptr[scan] == 0x2D && ptr[scan &+ 1] == 0x2D && ptr[scan &+ 2] == 0x3E {
                        closeEnd = scan &+ 3
                        break
                    }
                    scan &+= 1
                }
                guard closeEnd >= 0 else {
                    copyStart = n
                    break
                }
                copyStart = closeEnd
                open = -1
                var next = copyStart
                while next &+ 3 < n {
                    if ptr[next] == 0x3C && ptr[next &+ 1] == 0x21 && ptr[next &+ 2] == 0x2D && ptr[next &+ 3] == 0x2D {
                        open = next
                        break
                    }
                    next &+= 1
                }
            }
            if copyStart < n {
                out.append(contentsOf: UnsafeBufferPointer(start: ptr + copyStart, count: n &- copyStart))
            }
            return String(decoding: out, as: UTF8.self)
        }) {
            return fast
        }
        guard let first = markup.range(of: "<!--", options: .literal) else { return markup }
        var result = ""
        result.reserveCapacity(markup.utf8.count)
        var cursor = markup.startIndex
        var openRange: Range<String.Index>? = first
        while let open = openRange {
            result.append(contentsOf: markup[cursor..<open.lowerBound])
            if let close = markup.range(of: "-->", options: .literal, range: open.upperBound..<markup.endIndex) {
                cursor = close.upperBound
                openRange = markup.range(of: "<!--", options: .literal, range: cursor..<markup.endIndex)
            } else {
                cursor = markup.endIndex
                break
            }
        }
        if cursor < markup.endIndex {
            result.append(contentsOf: markup[cursor..<markup.endIndex])
        }
        return result
    }

    private static let extraEffectNeedle: StaticString = "zzw-extra-effect"
    private static let collapsibleNeedle: StaticString = "mw-collapsible-content"

    private static func containsExtraEffectBytes(_ ptr: UnsafePointer<UInt8>, _ count: Int) -> Bool {
        let needleLen = extraEffectNeedle.utf8CodeUnitCount
        guard count >= needleLen else { return false }
        let limit = count &- needleLen
        let needleBase = extraEffectNeedle.utf8Start
        var i = 0
        while i <= limit {
            if ptr[i] == 0x7A && ptr[i &+ 1] == 0x7A && ptr[i &+ 2] == 0x77
                && memcmp(ptr + i, needleBase, needleLen) == 0 {
                return true
            }
            i &+= 1
        }
        return false
    }

    private static func containsExtraEffectToken(_ markup: String) -> Bool {
        if let fast = markup.utf8.withContiguousStorageIfAvailable({ buf -> Bool in
            guard let ptr = buf.baseAddress else { return false }
            return containsExtraEffectBytes(ptr, buf.count)
        }) {
            return fast
        }
        return markup.contains("zzw-extra-effect")
    }

    private static func withoutExtraEffectDefinitions(_ markup: String) -> String {
        guard containsExtraEffectToken(markup) else { return markup }
        let original = Array(markup.utf8)
        let stripped = withoutExtraEffectDefinitionsBytes(original)
        return stripped.count == original.count ? markup : String(decoding: stripped, as: UTF8.self)
    }

    private static func withoutExtraEffectDefinitionsBytes(_ utf8: [UInt8]) -> [UInt8] {
        let hasNeedle = utf8.withUnsafeBufferPointer { buf -> Bool in
            guard let ptr = buf.baseAddress else { return false }
            return containsExtraEffectBytes(ptr, buf.count)
        }
        guard hasNeedle else { return utf8 }
        let n = utf8.count
        var out: [UInt8] = []
        out.reserveCapacity(n)
        var copyStart = 0
        var depth = 0
        var i = 0

        @inline(__always) func lower(_ b: UInt8) -> UInt8 { (b >= 0x41 && b <= 0x5A) ? (b &+ 32) : b }
        @inline(__always) func isWord(_ b: UInt8) -> Bool {
            (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) || (b >= 0x30 && b <= 0x39) || b == 0x5F
        }
        @inline(__always) func isSpace(_ b: UInt8) -> Bool {
            b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D || b == 0x0B || b == 0x0C
        }

        func attrHasExtraEffectClasses(_ start: Int, _ end: Int) -> Bool {
            var p = start
            while p &+ 6 < end {
                if isSpace(utf8[p]),
                   lower(utf8[p &+ 1]) == 0x63, lower(utf8[p &+ 2]) == 0x6C,
                   lower(utf8[p &+ 3]) == 0x61, lower(utf8[p &+ 4]) == 0x73,
                   lower(utf8[p &+ 5]) == 0x73 {
                    var q = p &+ 6
                    while q < end && isSpace(utf8[q]) { q &+= 1 }
                    guard q < end && utf8[q] == 0x3D else { p &+= 1; continue }
                    q &+= 1
                    while q < end && isSpace(utf8[q]) { q &+= 1 }
                    guard q < end && (utf8[q] == 0x22 || utf8[q] == 0x27) else { p &+= 1; continue }
                    let quote = utf8[q]
                    q &+= 1
                    let valStart = q
                    while q < end && utf8[q] != quote { q &+= 1 }
                    guard q < end else { return false }
                    var hasCollapsible = false
                    var hasExtra = false
                    let collLen = collapsibleNeedle.utf8CodeUnitCount
                    let extraLen = extraEffectNeedle.utf8CodeUnitCount
                    let collBase = collapsibleNeedle.utf8Start
                    let extraBase = extraEffectNeedle.utf8Start
                    return utf8.withUnsafeBufferPointer { buf in
                        guard let base = buf.baseAddress else { return false }
                        var tok = valStart
                        while tok < q {
                            while tok < q && isSpace(base[tok]) { tok &+= 1 }
                            let tStart = tok
                            while tok < q && !isSpace(base[tok]) { tok &+= 1 }
                            let tLen = tok &- tStart
                            if tLen == collLen && memcmp(base + tStart, collBase, collLen) == 0 {
                                hasCollapsible = true
                            } else if tLen == extraLen && memcmp(base + tStart, extraBase, extraLen) == 0 {
                                hasExtra = true
                            }
                        }
                        return hasCollapsible && hasExtra
                    }
                }
                p &+= 1
            }
            return false
        }

        while i &+ 5 < n {
            guard utf8[i] == 0x3C else { i &+= 1; continue }
            let isClose = utf8[i &+ 1] == 0x2F
            let sPos = isClose ? (i &+ 2) : (i &+ 1)
            guard sPos &+ 4 <= n,
                  lower(utf8[sPos]) == 0x73, lower(utf8[sPos &+ 1]) == 0x70,
                  lower(utf8[sPos &+ 2]) == 0x61, lower(utf8[sPos &+ 3]) == 0x6E else {
                i &+= 1
                continue
            }
            let afterSpan = sPos &+ 4
            guard afterSpan < n && !isWord(utf8[afterSpan]) else { i &+= 1; continue }
            var gt = afterSpan
            while gt < n && utf8[gt] != 0x3E { gt &+= 1 }
            guard gt < n else { break }
            if depth > 0 {
                depth += isClose ? -1 : 1
                if depth == 0 { copyStart = gt &+ 1 }
            } else if !isClose, afterSpan < gt, attrHasExtraEffectClasses(afterSpan, gt) {
                if i > copyStart { out.append(contentsOf: utf8[copyStart..<i]) }
                copyStart = i
                depth = 1
            }
            i = gt &+ 1
        }
        if copyStart == 0 && depth == 0 { return utf8 }
        if copyStart < n { out.append(contentsOf: utf8[copyStart..<n]) }
        return out
    }

    private enum Kind {
        case template, parameter, link

        var closing: [Character] {
            switch self {
            case .template: ["}", "}"]
            case .parameter: ["}", "}", "}"]
            case .link: ["]", "]"]
            }
        }
    }

    private struct Field {
        let range: Range<Int>
        let equal: Int?
    }

    private struct Group {
        let kind: Kind
        let start: Int
        var end: Int
        var fieldStart: Int
        var equal: Int?
        var fields: [Field] = []

        mutating func appendField(endingAt index: Int) {
            fields.append(Field(range: fieldStart..<index, equal: equal))
            fieldStart = index + 1
            equal = nil
        }
    }

    private struct ASCIIDocument {
        let bytes: [UInt8]
        let groups: [Group]
        let unclosed: Set<Int>

        init(bytes: [UInt8]) {
            self.bytes = bytes
            let n = bytes.count
            var groups: [Group] = []
            groups.reserveCapacity(8)
            var needsSort = false
            var stack: [Group] = []
            var index = 0
            while index < n {
                let b = bytes[index]
                if b == 0x3C, let end = Self.verbatimEnd(in: bytes, from: index) {
                    index = end
                    continue
                }
                if let kind = stack.last?.kind {
                    let closedLen: Int
                    switch kind {
                    case .template where index &+ 1 < n && b == 0x7D && bytes[index &+ 1] == 0x7D:
                        closedLen = 2
                    case .parameter where index &+ 2 < n && b == 0x7D && bytes[index &+ 1] == 0x7D && bytes[index &+ 2] == 0x7D:
                        closedLen = 3
                    case .link where index &+ 1 < n && b == 0x5D && bytes[index &+ 1] == 0x5D:
                        closedLen = 2
                    default:
                        closedLen = 0
                    }
                    if closedLen > 0 {
                        var closed = stack.removeLast()
                        closed.appendField(endingAt: index)
                        index &+= closedLen
                        closed.end = index
                        if let last = groups.last, closed.start < last.start { needsSort = true }
                        groups.append(closed)
                        continue
                    }
                }
                if b == 0x7B && index &+ 1 < n && bytes[index &+ 1] == 0x7B {
                    let isParam = index &+ 2 < n && bytes[index &+ 2] == 0x7B
                    let len = isParam ? 3 : 2
                    stack.append(Group(kind: isParam ? .parameter : .template, start: index, end: index, fieldStart: index &+ len))
                    index &+= len
                    continue
                }
                if b == 0x5B && index &+ 1 < n && bytes[index &+ 1] == 0x5B {
                    stack.append(Group(kind: .link, start: index, end: index, fieldStart: index &+ 2))
                    index &+= 2
                    continue
                }
                if let last = stack.indices.last {
                    if b == 0x7C {
                        stack[last].appendField(endingAt: index)
                    } else if b == 0x3D, stack[last].equal == nil {
                        stack[last].equal = index
                    }
                }
                index &+= 1
            }
            if needsSort { groups.sort { $0.start < $1.start } }
            self.groups = groups
            unclosed = stack.isEmpty ? [] : Set(stack.map(\.start))
        }

        private static let verbatimTags: [(open: [UInt8], close: [UInt8])] = [
            (Array("<gallery".utf8), Array("</gallery".utf8)),
            (Array("<nowiki".utf8), Array("</nowiki".utf8)),
        ]

        @inline(__always)
        private static func isSpace(_ b: UInt8) -> Bool {
            b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D || b == 0x0B || b == 0x0C
        }

        @inline(__always)
        private static func hasCaseInsensitivePrefix(_ bytes: [UInt8], from pos: Int, _ lower: [UInt8]) -> Bool {
            guard pos &+ lower.count <= bytes.count else { return false }
            var k = 0
            while k < lower.count {
                let raw = bytes[pos &+ k]
                let c = (raw >= 0x41 && raw <= 0x5A) ? (raw &+ 32) : raw
                if c != lower[k] { return false }
                k &+= 1
            }
            return true
        }

        private static func verbatimEnd(in bytes: [UInt8], from start: Int) -> Int? {
            let n = bytes.count
            for tag in verbatimTags {
                guard hasCaseInsensitivePrefix(bytes, from: start, tag.open) else { continue }
                let afterTag = start &+ tag.open.count
                guard afterTag < n else { return nil }
                let boundary = bytes[afterTag]
                guard boundary == 0x3E || boundary == 0x2F || isSpace(boundary) else { continue }
                var openEnd = afterTag
                while openEnd < n && bytes[openEnd] != 0x3E { openEnd &+= 1 }
                guard openEnd < n else { return nil }
                if bytes[openEnd &- 1] == 0x2F { return openEnd &+ 1 }
                var cursor = openEnd &+ 1
                while cursor < n {
                    if bytes[cursor] == 0x3C, hasCaseInsensitivePrefix(bytes, from: cursor, tag.close) {
                        var closeCursor = cursor &+ tag.close.count
                        while closeCursor < n && isSpace(bytes[closeCursor]) { closeCursor &+= 1 }
                        if closeCursor < n && bytes[closeCursor] == 0x3E {
                            return closeCursor &+ 1
                        }
                    }
                    cursor &+= 1
                }
                return nil
            }
            return nil
        }

        func text(_ range: Range<Int>) -> String {
            var lo = range.lowerBound
            var hi = range.upperBound
            while lo < hi && Self.isSpace(bytes[lo]) { lo &+= 1 }
            while hi > lo && Self.isSpace(bytes[hi &- 1]) { hi &-= 1 }
            if lo == hi { return "" }
            return String(decoding: bytes[lo..<hi], as: UTF8.self)
        }

        func normalizedKey(_ range: Range<Int>) -> String {
            let (lo, hi) = trimmedKeyBounds(range)
            guard lo < hi else { return "" }
            let count = hi &- lo
            return String(unsafeUninitializedCapacity: count) { out in
                var k = 0
                while k < count {
                    let b = bytes[lo &+ k]
                    if b >= 0x41 && b <= 0x5A { out[k] = b &+ 32 }
                    else if b == 0x5F { out[k] = 0x20 }
                    else { out[k] = b }
                    k &+= 1
                }
                return count
            }
        }

        @inline(__always)
        private func trimmedKeyBounds(_ range: Range<Int>) -> (Int, Int) {
            var lo = range.lowerBound
            var hi = range.upperBound
            while lo < hi && (Self.isSpace(bytes[lo]) || bytes[lo] == 0x5F) { lo &+= 1 }
            while hi > lo && (Self.isSpace(bytes[hi &- 1]) || bytes[hi &- 1] == 0x5F) { hi &-= 1 }
            return (lo, hi)
        }

        @inline(__always)
        private static func normByte(_ b: UInt8) -> UInt8 {
            if b >= 0x41 && b <= 0x5A { return b &+ 32 }
            if b == 0x5F { return 0x20 }
            return b
        }

        @inline(__always)
        func equalsNormalizedKey(_ range: Range<Int>, _ expected: [UInt8]) -> Bool {
            let (lo, hi) = trimmedKeyBounds(range)
            let count = hi &- lo
            guard count == expected.count else { return false }
            var k = 0
            while k < count {
                if Self.normByte(bytes[lo &+ k]) != expected[k] { return false }
                k &+= 1
            }
            return true
        }

        @inline(__always)
        private func equalsNormalizedLiteral(_ lo: Int, _ hi: Int, _ literal: StaticString) -> Bool {
            let count = hi &- lo
            guard count == literal.utf8CodeUnitCount else { return false }
            let exp = literal.utf8Start
            var k = 0
            while k < count {
                if Self.normByte(bytes[lo &+ k]) != exp[k] { return false }
                k &+= 1
            }
            return true
        }

        @inline(__always)
        private func firstGroupIndex(atOrAfter pos: Int) -> Int {
            var lo = 0
            var hi = groups.count
            while lo < hi {
                let mid = (lo &+ hi) >> 1
                if groups[mid].start < pos {
                    lo = mid &+ 1
                } else {
                    hi = mid
                }
            }
            return lo
        }

        func render(_ range: Range<Int>, highlighted: Bool, depth: Int, into builder: inout ParagraphBuilder) {
            guard depth < 64 else { return }
            let end = range.upperBound
            var bold = false
            var index = range.lowerBound
            var textStart = index
            let hasUnclosed = !unclosed.isEmpty
            let groupCount = groups.count
            var groupIdx = groupCount > 0 ? firstGroupIndex(atOrAfter: index) : 0
            while index < end {
                let b = bytes[index]
                if b == 0x7B || b == 0x5B {
                    if hasUnclosed && unclosed.contains(index) {
                        builder.appendASCII(bytes, textStart..<index, highlighted: highlighted || bold)
                        return
                    }
                    while groupIdx < groupCount && groups[groupIdx].start < index { groupIdx &+= 1 }
                    if groupIdx < groupCount {
                        let group = groups[groupIdx]
                        if group.start == index && group.end <= end {
                            builder.appendASCII(bytes, textStart..<index, highlighted: highlighted || bold)
                            if let content = visibleField(in: group) {
                                render(content.range, highlighted: highlighted || bold || content.highlighted,
                                       depth: depth &+ 1, into: &builder)
                            }
                            index = group.end
                            textStart = index
                            groupIdx &+= 1
                            continue
                        }
                    }
                }
                if b == 0x27 && index &+ 1 < end && bytes[index &+ 1] == 0x27 {
                    builder.appendASCII(bytes, textStart..<index, highlighted: highlighted || bold)
                    var length = 2
                    while index &+ length < end && bytes[index &+ length] == 0x27 { length &+= 1 }
                    if length >= 3 { bold.toggle() }
                    index &+= length
                    textStart = index
                } else if (b == 0x7D || b == 0x5D) && index &+ 1 < end && bytes[index &+ 1] == b {
                    builder.appendASCII(bytes, textStart..<index, highlighted: highlighted || bold)
                    index &+= 2
                    textStart = index
                } else {
                    index &+= 1
                }
            }
            builder.appendASCII(bytes, textStart..<index, highlighted: highlighted || bold)
        }

        private func visibleField(in group: Group) -> (range: Range<Int>, highlighted: Bool)? {
            guard let first = group.fields.first else { return nil }
            let fields = group.fields.dropFirst()
            switch group.kind {
            case .link:
                let (lo, hi) = trimmedKeyBounds(first.range)
                var colon = lo
                while colon < hi && bytes[colon] != 0x3A { colon &+= 1 }
                if colon > lo {
                    let nsLen = colon &- lo
                    if (nsLen == 4 && equalsNormalizedLiteral(lo, colon, "file"))
                        || (nsLen == 5 && equalsNormalizedLiteral(lo, colon, "image"))
                        || (nsLen == 8 && equalsNormalizedLiteral(lo, colon, "category")) {
                        return nil
                    }
                }
                let selected = fields.last?.range ?? first.range
                if fields.isEmpty {
                    var p = selected.lowerBound
                    while p < selected.upperBound {
                        if bytes[p] == 0x23 { return (selected.lowerBound..<p, false) }
                        p &+= 1
                    }
                }
                return (selected, false)
            case .parameter:
                return fields.first.map { ($0.range, false) }
            case .template:
                let (lo, hi) = trimmedKeyBounds(first.range)
                let len = hi &- lo
                switch len {
                case 4:
                    if equalsNormalizedLiteral(lo, hi, "nobr") || equalsNormalizedLiteral(lo, hi, "note") {
                        return fields.first.map { ($0.range, false) }
                    }
                case 5:
                    if equalsNormalizedLiteral(lo, hi, "color") {
                        return fields.dropFirst().first.map { ($0.range, true) }
                    }
                    if equalsNormalizedLiteral(lo, hi, "small") || equalsNormalizedLiteral(lo, hi, "large") {
                        return fields.first.map { ($0.range, false) }
                    }
                case 6:
                    if equalsNormalizedLiteral(lo, hi, "colour") {
                        return fields.dropFirst().first.map { ($0.range, true) }
                    }
                    if equalsNormalizedLiteral(lo, hi, "nowrap") {
                        return fields.first.map { ($0.range, false) }
                    }
                case 7 where equalsNormalizedLiteral(lo, hi, "tooltip"):
                    return fields.first.map { ($0.range, true) }
                case 8 where equalsNormalizedLiteral(lo, hi, "glossary"):
                    return fields.first.map { ($0.range, true) }
                case 12:
                    if equalsNormalizedLiteral(lo, hi, "colored text") {
                        return fields.dropFirst().first.map { ($0.range, true) }
                    }
                    if equalsNormalizedLiteral(lo, hi, "extra effect") {
                        return fields.first.map { ($0.range, true) }
                    }
                case 14 where equalsNormalizedLiteral(lo, hi, "special effect"):
                    return fields.first.map { ($0.range, true) }
                default:
                    break
                }
                for field in fields {
                    guard let equal = field.equal else { continue }
                    let (kLo, kHi) = trimmedKeyBounds(field.range.lowerBound..<equal)
                    let kLen = kHi &- kLo
                    if (kLen == 4 && equalsNormalizedLiteral(kLo, kHi, "text"))
                        || (kLen == 5 && equalsNormalizedLiteral(kLo, kHi, "label"))
                        || (kLen == 11 && equalsNormalizedLiteral(kLo, kHi, "description")) {
                        return ((equal &+ 1)..<field.range.upperBound, false)
                    }
                }
                return nil
            }
        }
    }

    private struct Document {
        let characters: [Character]
        let groups: [Int: Group]
        let unclosed: Set<Int>

        init(_ markup: String) {
            let characters = Array(markup)
            self.characters = characters
            var groups: [Int: Group] = [:]
            var stack: [Group] = []
            var index = 0
            while index < characters.count {
                let remaining = characters[index...]
                if characters[index] == "<", let end = Self.verbatimEnd(in: remaining) {
                    index = end
                    continue
                }
                if let kind = stack.last?.kind, remaining.starts(with: kind.closing) {
                    var closed = stack.removeLast()
                    closed.appendField(endingAt: index)
                    index += kind.closing.count
                    closed.end = index
                    groups[closed.start] = closed
                    continue
                }

                let opening: (kind: Kind, count: Int)?
                switch characters[index] {
                case "{" where remaining.starts(with: "{{{"): opening = (.parameter, 3)
                case "{" where remaining.starts(with: "{{"): opening = (.template, 2)
                case "[" where remaining.starts(with: "[["): opening = (.link, 2)
                default: opening = nil
                }
                if let opening {
                    stack.append(Group(kind: opening.kind, start: index, end: index, fieldStart: index + opening.count))
                    index += opening.count
                    continue
                }

                if let last = stack.indices.last {
                    if characters[index] == "|" {
                        stack[last].appendField(endingAt: index)
                    } else if characters[index] == "=", stack[last].equal == nil {
                        stack[last].equal = index
                    }
                }
                index += 1
            }
            self.groups = groups
            unclosed = Set(stack.map(\.start))
        }

        private static let verbatimTags: [(open: [UInt8], close: [UInt8])] = [
            (Array("<gallery".utf8), Array("</gallery".utf8)),
            (Array("<nowiki".utf8), Array("</nowiki".utf8)),
        ]

        private static func hasCaseInsensitiveASCIIPrefix(
            _ slice: ArraySlice<Character>,
            _ lowercaseASCII: [UInt8]
        ) -> Bool {
            guard slice.count >= lowercaseASCII.count else { return false }
            var index = slice.startIndex
            for expected in lowercaseASCII {
                guard let raw = slice[index].asciiValue else { return false }
                let lowered = (65...90).contains(raw) ? raw + 32 : raw
                if lowered != expected { return false }
                index += 1
            }
            return true
        }

        private static func verbatimEnd(in remaining: ArraySlice<Character>) -> Int? {
            for tag in verbatimTags {
                guard hasCaseInsensitiveASCIIPrefix(remaining, tag.open) else { continue }
                let afterTag = remaining.startIndex + tag.open.count
                guard afterTag < remaining.endIndex else { return nil }
                let boundary = remaining[afterTag]
                guard boundary == ">" || boundary == "/" || boundary.isWhitespace else { continue }
                guard let openEnd = remaining[afterTag...].firstIndex(of: ">") else { return nil }
                if remaining[openEnd - 1] == "/" { return openEnd + 1 }
                var cursor = openEnd + 1
                while cursor < remaining.endIndex {
                    if remaining[cursor] == "<",
                       hasCaseInsensitiveASCIIPrefix(remaining[cursor...], tag.close) {
                        var closeCursor = cursor + tag.close.count
                        while closeCursor < remaining.endIndex, remaining[closeCursor].isWhitespace {
                            closeCursor += 1
                        }
                        if closeCursor < remaining.endIndex, remaining[closeCursor] == ">" {
                            return closeCursor + 1
                        }
                    }
                    cursor += 1
                }
                return nil
            }
            return nil
        }

        func text(_ range: Range<Int>) -> String {
            String(characters[range]).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        func render(_ range: Range<Int>, highlighted: Bool, depth: Int, into builder: inout ParagraphBuilder) {
            guard depth < 64 else { return }
            var bold = false
            var index = range.lowerBound
            var textStart = index
            while index < range.upperBound {
                let remaining = characters[index..<range.upperBound]
                if unclosed.contains(index) {
                    builder.append(characters[textStart..<index], highlighted: highlighted || bold)
                    return
                }
                if let group = groups[index], group.end <= range.upperBound {
                    builder.append(characters[textStart..<index], highlighted: highlighted || bold)
                    if let content = visibleField(in: group) {
                        render(content.range, highlighted: highlighted || bold || content.highlighted, depth: depth + 1,
                               into: &builder)
                    }
                    index = group.end
                    textStart = index
                } else if characters[index] == "'", remaining.starts(with: "''") {
                    builder.append(characters[textStart..<index], highlighted: highlighted || bold)
                    let length = remaining.prefix(while: { $0 == "'" }).count
                    if length >= 3 { bold.toggle() }
                    index += length
                    textStart = index
                } else if remaining.starts(with: "}}") || remaining.starts(with: "]]") {
                    builder.append(characters[textStart..<index], highlighted: highlighted || bold)
                    index += 2
                    textStart = index
                } else {
                    index += 1
                }
            }
            builder.append(characters[textStart..<index], highlighted: highlighted || bold)
        }

        private func visibleField(in group: Group) -> (range: Range<Int>, highlighted: Bool)? {
            guard let first = group.fields.first else { return nil }
            let name = WikiTemplateParser.key(text(first.range))
            let fields = group.fields.dropFirst()
            switch group.kind {
            case .link:
                let namespace = name.split(separator: ":", maxSplits: 1).first
                if ["file", "image", "category"].contains(namespace.map(String.init) ?? "") { return nil }
                let selected = fields.last?.range ?? first.range
                if fields.isEmpty, let anchor = characters[selected].firstIndex(of: "#") {
                    return (selected.lowerBound..<anchor, false)
                }
                return (selected, false)
            case .parameter:
                return fields.first.map { ($0.range, false) }
            case .template:
                switch name {
                case "color", "colour", "colored text":
                    return fields.dropFirst().first.map { ($0.range, true) }
                case "special effect", "extra effect", "glossary", "tooltip":
                    return fields.first.map { ($0.range, true) }
                case "nowrap", "small", "large", "nobr", "note":
                    return fields.first.map { ($0.range, false) }
                default:
                    for field in fields {
                        guard let equal = field.equal else { continue }
                        let label = WikiTemplateParser.key(text(field.range.lowerBound..<equal))
                        if ["text", "label", "description"].contains(label) {
                            return ((equal + 1)..<field.range.upperBound, false)
                        }
                    }
                    return nil
                }
            }
        }
    }

    private struct ParagraphBuilder {
        var paragraphs: [StructuredMechanic.Paragraph] = []
        private var spans: [StructuredMechanic.Span] = []
        private var text = ""
        private var asciiBytes: [UInt8] = []
        private var style = StructuredMechanic.Span.Style.plain
        let variables: [Int: String]?
        private var space = false
        private var lineBreaks = 0

        init(variables: [Int: String]?) {
            self.variables = variables
            asciiBytes.reserveCapacity(128)
        }

        private mutating func promoteASCIIToString() {
            if !asciiBytes.isEmpty {
                text.append(String(decoding: asciiBytes, as: UTF8.self))
                asciiBytes.removeAll(keepingCapacity: true)
            }
        }

        private static func decodeASCIIEntities(_ bytes: [UInt8], _ range: Range<Int>) -> [UInt8]? {
            var out: [UInt8] = []
            out.reserveCapacity(range.count)
            var copyStart = range.lowerBound
            var i = range.lowerBound
            let end = range.upperBound
            while i < end {
                guard bytes[i] == 0x26 else { i &+= 1; continue }
                let ampStart = i
                var scan = i &+ 1
                var replacement: UInt8?
                if scan < end {
                    let first = bytes[scan]
                    if first == 0x23 {
                        scan &+= 1
                        var isHex = false
                        if scan < end && (bytes[scan] == 0x78 || bytes[scan] == 0x58) {
                            isHex = true
                            scan &+= 1
                        }
                        let digitStart = scan
                        var value: UInt32 = 0
                        var overflow = false
                        if isHex {
                            while scan < end {
                                let b = bytes[scan]
                                let d: UInt32
                                if b >= 0x30 && b <= 0x39 { d = UInt32(b &- 0x30) }
                                else if b >= 0x41 && b <= 0x46 { d = UInt32(b &- 0x37) }
                                else if b >= 0x61 && b <= 0x66 { d = UInt32(b &- 0x57) }
                                else { break }
                                if value > 0x0FFF_FFFF { overflow = true } else { value = (value << 4) | d }
                                scan &+= 1
                            }
                        } else {
                            while scan < end && bytes[scan] >= 0x30 && bytes[scan] <= 0x39 {
                                let d = UInt32(bytes[scan] &- 0x30)
                                let (m, o1) = value.multipliedReportingOverflow(by: 10)
                                let (a, o2) = m.addingReportingOverflow(d)
                                if o1 || o2 { overflow = true } else { value = a }
                                scan &+= 1
                            }
                        }
                        if scan > digitStart && scan < end && bytes[scan] == 0x3B {
                            if !overflow, let scalar = UnicodeScalar(value) {
                                if scalar.value < 0x80 {
                                    replacement = UInt8(scalar.value)
                                } else {
                                    return nil
                                }
                            }
                            if let rep = replacement {
                                if copyStart < ampStart { out.append(contentsOf: bytes[copyStart..<ampStart]) }
                                out.append(rep)
                                copyStart = scan &+ 1
                            }
                            i = scan &+ 1
                            continue
                        }
                    } else if (first >= 0x41 && first <= 0x5A) || (first >= 0x61 && first <= 0x7A) {
                        let nameStart = scan
                        while scan < end {
                            let b = bytes[scan]
                            if (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) { scan &+= 1 } else { break }
                        }
                        if scan < end && bytes[scan] == 0x3B {
                            let len = scan &- nameStart
                            if len == 2 {
                                if bytes[nameStart] == 0x6C && bytes[nameStart &+ 1] == 0x74 { replacement = 0x3C }
                                else if bytes[nameStart] == 0x67 && bytes[nameStart &+ 1] == 0x74 { replacement = 0x3E }
                            } else if len == 3 {
                                if bytes[nameStart] == 0x61 && bytes[nameStart &+ 1] == 0x6D && bytes[nameStart &+ 2] == 0x70 {
                                    replacement = 0x26
                                }
                            } else if len == 4 {
                                let b0 = bytes[nameStart], b1 = bytes[nameStart &+ 1], b2 = bytes[nameStart &+ 2], b3 = bytes[nameStart &+ 3]
                                if b0 == 0x71 && b1 == 0x75 && b2 == 0x6F && b3 == 0x74 { replacement = 0x22 }
                                else if b0 == 0x61 && b1 == 0x70 && b2 == 0x6F && b3 == 0x73 { replacement = 0x27 }
                                else if b0 == 0x6E && b1 == 0x62 && b2 == 0x73 && b3 == 0x70 { replacement = 0x20 }
                            }
                            if let rep = replacement {
                                if copyStart < ampStart { out.append(contentsOf: bytes[copyStart..<ampStart]) }
                                out.append(rep)
                                copyStart = scan &+ 1
                            } else {
                                let name = String(decoding: bytes[nameStart..<scan], as: UTF8.self)
                                if namedEntities[name] != nil { return nil }
                            }
                            i = scan &+ 1
                            continue
                        }
                    }
                }
                i = ampStart &+ 1
            }
            if copyStart == range.lowerBound { return nil }
            if copyStart < end { out.append(contentsOf: bytes[copyStart..<end]) }
            return out
        }

        mutating func appendASCII(_ bytes: [UInt8], _ range: Range<Int>, highlighted: Bool) {
            guard !range.isEmpty else { return }
            var hasAmp = false
            var p = range.lowerBound
            let end = range.upperBound
            while p < end {
                if bytes[p] == 0x26 { hasAmp = true; break }
                p &+= 1
            }
            if hasAmp {
                if let decoded = Self.decodeASCIIEntities(bytes, range) {
                    appendASCIIUnescaped(decoded, 0..<decoded.count, highlighted: highlighted)
                } else {
                    appendDecoded(Self.decodeEntities(String(decoding: bytes[range], as: UTF8.self)), highlighted: highlighted)
                }
                return
            }
            appendASCIIUnescaped(bytes, range, highlighted: highlighted)
        }

        private mutating func appendASCIIUnescaped(_ bytes: [UInt8], _ range: Range<Int>, highlighted: Bool) {
            let end = range.upperBound
            let nextStyle: StructuredMechanic.Span.Style = highlighted ? .highlighted : .plain
            var i = range.lowerBound
            while i < end {
                let b = bytes[i]
                if b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D || b == 0x0B || b == 0x0C {
                    space = true
                    if b == 0x0A {
                        lineBreaks &+= 1
                        i &+= 1
                    } else if b == 0x0D {
                        lineBreaks &+= 1
                        if i &+ 1 < end && bytes[i &+ 1] == 0x0A {
                            i &+= 2
                        } else {
                            i &+= 1
                        }
                    } else {
                        i &+= 1
                    }
                } else {
                    if lineBreaks > 1 { finishParagraph() }
                    let hasContent = !text.isEmpty || !asciiBytes.isEmpty || !spans.isEmpty
                    if space && hasContent {
                        if text.isEmpty { asciiBytes.append(0x20) } else { text.append(" ") }
                    }
                    if nextStyle != style {
                        finishSpan()
                        style = nextStyle
                    }
                    var wordEnd = i &+ 1
                    while wordEnd < end {
                        let wb = bytes[wordEnd]
                        if wb == 0x20 || wb == 0x09 || wb == 0x0A || wb == 0x0D || wb == 0x0B || wb == 0x0C {
                            break
                        }
                        wordEnd &+= 1
                    }
                    if text.isEmpty {
                        asciiBytes.append(contentsOf: bytes[i..<wordEnd])
                    } else {
                        text.append(String(decoding: bytes[i..<wordEnd], as: UTF8.self))
                    }
                    space = false
                    lineBreaks = 0
                    i = wordEnd
                }
            }
        }

        private mutating func appendDecoded(_ decoded: String, highlighted: Bool) {
            promoteASCIIToString()
            let nextStyle: StructuredMechanic.Span.Style = highlighted ? .highlighted : .plain
            for character in decoded {
                if character.isWhitespace {
                    space = true
                    if character.isNewline { lineBreaks += 1 }
                } else {
                    if lineBreaks > 1 { finishParagraph() }
                    if space, !text.isEmpty || !spans.isEmpty { text.append(" ") }
                    if nextStyle != style {
                        finishSpan()
                        style = nextStyle
                    }
                    text.append(character)
                    space = false
                    lineBreaks = 0
                }
            }
        }

        mutating func append(_ slice: ArraySlice<Character>, highlighted: Bool) {
            guard !slice.isEmpty else { return }
            appendDecoded(Self.decodeEntities(String(slice)), highlighted: highlighted)
        }

        mutating func finishParagraph() {
            finishSpan()
            if !spans.isEmpty {
                paragraphs.append(.init(spans: spans))
                spans = []
            }
            space = false
            lineBreaks = 0
        }

        private mutating func finishSpan() {
            if text.isEmpty {
                guard !asciiBytes.isEmpty else { return }
                var mayMatchToken = false
                var hasApostrophe = false
                for b in asciiBytes {
                    if b >= 0x30 && b <= 0x39 { mayMatchToken = true }
                    if b == 0x27 { hasApostrophe = true; mayMatchToken = true; break }
                }
                if !mayMatchToken {
                    spans.append(.init(text: String(decoding: asciiBytes, as: UTF8.self), style: style))
                    asciiBytes.removeAll(keepingCapacity: true)
                    return
                }
                if !hasApostrophe {
                    finishSpanASCIIBytes(asciiBytes)
                    asciiBytes.removeAll(keepingCapacity: true)
                    return
                }
                promoteASCIIToString()
            }
            guard !text.isEmpty else { return }
            var mayMatchToken = false
            var unicode = false
            for byte in text.utf8 {
                if (0x30...0x39).contains(byte) { mayMatchToken = true }
                if byte >= 0x80 || byte == 0x27 {
                    unicode = true
                    mayMatchToken = true
                    break
                }
            }
            if !mayMatchToken {
                spans.append(.init(text: text, style: style))
                text = ""
                return
            }
            if !unicode {
                finishSpanASCIIBytes(Array(text.utf8))
                text = ""
                return
            }
            let ns = text as NSString
            let matches = WikiTemplateParser.unicodeTokens.matches(
                in: text, options: [], range: NSRange(location: 0, length: ns.length)
            )
            if matches.isEmpty {
                spans.append(.init(text: text, style: style))
                text = ""
                return
            }
            var cursor = 0
            for match in matches {
                let varRange = match.range(at: 1)
                let isVar = varRange.location != NSNotFound
                if isVar, variables == nil { continue }
                if cursor < match.range.location {
                    let prefix = ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                    spans.append(.init(text: prefix, style: style))
                }
                if isVar, let id = Int(ns.substring(with: varRange)) {
                    let value = variables?[id] ?? "?"
                    let pctRange = match.range(at: 2)
                    let pct = pctRange.location != NSNotFound ? ns.substring(with: pctRange) : ""
                    let suffix = value.hasSuffix("%") ? "" : pct
                    spans.append(.init(text: value + suffix, style: .highlighted, kind: .variable, variableIndex: id))
                } else {
                    spans.append(.init(text: ns.substring(with: match.range), style: style, kind: .fixed))
                }
                cursor = match.range.location + match.range.length
            }
            if cursor < ns.length {
                spans.append(.init(text: ns.substring(from: cursor), style: style))
            }
            text = ""
        }

        private static let perfPointsBytes: [UInt8] = Array("Performance Points".utf8)

        private mutating func finishSpanASCIIBytes(_ bytes: [UInt8]) {
            let n = bytes.count
            @inline(__always) func isDigit(_ b: UInt8) -> Bool { b >= 0x30 && b <= 0x39 }
            @inline(__always) func isAlpha(_ b: UInt8) -> Bool { (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) }
            @inline(__always) func isWord(_ b: UInt8) -> Bool { isAlpha(b) || isDigit(b) || b == 0x5F }
            @inline(__always) func isAlnum(_ b: UInt8) -> Bool { isAlpha(b) || isDigit(b) }
            @inline(__always) func isHorizSpace(_ b: UInt8) -> Bool { b == 0x20 || b == 0x09 }
            @inline(__always) func scanNumber(_ from: Int) -> Int {
                var p = from
                while p < n && isDigit(bytes[p]) { p &+= 1 }
                while p &+ 1 < n && (bytes[p] == 0x2C || bytes[p] == 0x2E) && isDigit(bytes[p &+ 1]) {
                    p &+= 2
                    while p < n && isDigit(bytes[p]) { p &+= 1 }
                }
                return p
            }

            let perfPoints = Self.perfPointsBytes
            var cursor = 0
            var i = 0
            var matchedAny = false

            while i < n {
                let b = bytes[i]
                if b == 0x28, i &+ 5 < n,
                   bytes[i &+ 1] == 0x76, bytes[i &+ 2] == 0x61, bytes[i &+ 3] == 0x72,
                   bytes[i &+ 4] >= 0x31 && bytes[i &+ 4] <= 0x39 {
                    var p = i &+ 5
                    while p < n && isDigit(bytes[p]) { p &+= 1 }
                    if p < n && bytes[p] == 0x29 {
                        let idStart = i &+ 4
                        let idEnd = p
                        p &+= 1
                        let hasPct = p < n && bytes[p] == 0x25
                        if hasPct { p &+= 1 }
                        if let variables {
                            var id = 0
                            var overflow = false
                            for k in idStart..<idEnd {
                                let (m, o1) = id.multipliedReportingOverflow(by: 10)
                                let (a, o2) = m.addingReportingOverflow(Int(bytes[k] &- 0x30))
                                if o1 || o2 { overflow = true; break }
                                id = a
                            }
                            if !overflow {
                                matchedAny = true
                                if cursor < i {
                                    spans.append(.init(text: String(decoding: bytes[cursor..<i], as: UTF8.self), style: style))
                                }
                                let value = variables[id] ?? "?"
                                let suffix = (hasPct && !value.hasSuffix("%")) ? "%" : ""
                                spans.append(.init(text: value + suffix, style: .highlighted, kind: .variable, variableIndex: id))
                                cursor = p
                            }
                        }
                        i = p
                        continue
                    }
                }
                if isDigit(b), (i == 0 || !isWord(bytes[i &- 1])) {
                    var p = scanNumber(i)
                    while p &+ 1 < n && bytes[p] == 0x2F && isDigit(bytes[p &+ 1]) {
                        p = scanNumber(p &+ 1)
                    }
                    var end = p
                    if p < n && bytes[p] == 0x25 {
                        end = p &+ 1
                    } else if p < n && bytes[p] == 0x73 && (p &+ 1 == n || !isWord(bytes[p &+ 1])) {
                        end = p &+ 1
                    } else if p < n && isHorizSpace(bytes[p]) {
                        var sp = p
                        while sp < n && isHorizSpace(bytes[sp]) { sp &+= 1 }
                        if sp &+ perfPoints.count <= n {
                            var eq = true
                            for k in 0..<perfPoints.count {
                                if bytes[sp &+ k] != perfPoints[k] { eq = false; break }
                            }
                            if eq && (sp &+ perfPoints.count == n || !isWord(bytes[sp &+ perfPoints.count])) {
                                end = sp &+ perfPoints.count
                            }
                        }
                    }
                    if end == n || !isAlnum(bytes[end]) {
                        matchedAny = true
                        if cursor < i {
                            spans.append(.init(text: String(decoding: bytes[cursor..<i], as: UTF8.self), style: style))
                        }
                        spans.append(.init(text: String(decoding: bytes[i..<end], as: UTF8.self), style: style, kind: .fixed))
                        cursor = end
                        i = end
                        continue
                    }
                }
                i &+= 1
            }

            if !matchedAny {
                spans.append(.init(text: String(decoding: bytes, as: UTF8.self), style: style))
            } else if cursor < n {
                spans.append(.init(text: String(decoding: bytes[cursor..<n], as: UTF8.self), style: style))
            }
        }

        private static let namedEntities: [String: String] = [
            "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
            "ndash": "–", "mdash": "—", "times": "×", "minus": "−", "hellip": "…",
            "ldquo": "“", "rdquo": "”", "lsquo": "‘", "rsquo": "’",
        ]

        private static func decodeEntities(_ text: String) -> String {
            guard text.utf8.contains(0x26) else { return text } // '&'
            var decoded = ""
            decoded.reserveCapacity(text.utf8.count)
            let utf8 = text.utf8
            var copyStart = utf8.startIndex
            var i = utf8.startIndex
            let end = utf8.endIndex
            while i < end {
                guard utf8[i] == 0x26 else {
                    i = utf8.index(after: i)
                    continue
                }
                let ampStart = i
                var scan = utf8.index(after: i)
                var valid = false
                var isHex = false
                var isDec = false
                var digitStart = scan
                if scan < end {
                    let first = utf8[scan]
                    if first == 0x23 { // '#'
                        scan = utf8.index(after: scan)
                        if scan < end, (utf8[scan] == 0x78 || utf8[scan] == 0x58) { // x or X
                            isHex = true
                            scan = utf8.index(after: scan)
                            digitStart = scan
                            while scan < end {
                                let b = utf8[scan]
                                if (b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x46) || (b >= 0x61 && b <= 0x66) {
                                    scan = utf8.index(after: scan)
                                } else {
                                    break
                                }
                            }
                            valid = scan > digitStart && scan < end && utf8[scan] == 0x3B
                        } else {
                            isDec = true
                            digitStart = scan
                            while scan < end, utf8[scan] >= 0x30 && utf8[scan] <= 0x39 {
                                scan = utf8.index(after: scan)
                            }
                            valid = scan > digitStart && scan < end && utf8[scan] == 0x3B
                        }
                    } else if (first >= 0x41 && first <= 0x5A) || (first >= 0x61 && first <= 0x7A) {
                        digitStart = scan
                        while scan < end {
                            let b = utf8[scan]
                            if (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) {
                                scan = utf8.index(after: scan)
                            } else {
                                break
                            }
                        }
                        valid = scan < end && utf8[scan] == 0x3B
                    }
                }
                if valid {
                    let afterSemi = utf8.index(after: scan)
                    // A combining mark on the semicolon makes it part of a different grapheme.
                    if afterSemi < end, utf8[afterSemi] >= 0x80, String.Index(afterSemi, within: text) == nil {
                        i = afterSemi
                        continue
                    }
                    let replacement: String?
                    if isHex {
                        replacement = UInt32(text[digitStart..<scan], radix: 16).flatMap(UnicodeScalar.init).map(String.init)
                    } else if isDec {
                        replacement = UInt32(text[digitStart..<scan]).flatMap(UnicodeScalar.init).map(String.init)
                    } else {
                        replacement = namedEntities[String(text[digitStart..<scan])]
                    }
                    if let replacement {
                        decoded.append(contentsOf: text[copyStart..<ampStart])
                        decoded.append(replacement)
                        copyStart = afterSemi
                    }
                    i = afterSemi
                } else {
                    i = utf8.index(after: ampStart)
                }
            }
            if copyStart == utf8.startIndex { return text }
            if copyStart < end { decoded.append(contentsOf: text[copyStart..<end]) }
            return decoded
        }
    }
}
