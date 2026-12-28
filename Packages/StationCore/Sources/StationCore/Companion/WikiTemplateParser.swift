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
        let document = Document(withoutComments(markup))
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
        let document = Document(cleaned(source))
        var builder = ParagraphBuilder(variables: variables)
        document.render(0..<document.characters.count, highlighted: false, depth: 0, into: &builder)
        builder.finishParagraph()
        return StructuredMechanic(paragraphs: builder.paragraphs)
    }

    private static let varPercentRegex = try! NSRegularExpression(pattern: #"(\(var[1-9][0-9]*\))(\}\})%"#)
    private static let stripBlocksRegex = try! NSRegularExpression(pattern: #"(?is)<(ref|script|style|gallery)\b[^>]*?(?:/>|>.*?</\1\s*>)"#)
    private static let stripHeadingsTablesRegex = try! NSRegularExpression(pattern: #"(?im)^\h*(?:={2,}\h*(.*?)\h*={2,}|\{\|[^\n]*|\|\}|\|[-+][^\n]*)\h*$"#)
    private static let stripListPrefixRegex = try! NSRegularExpression(pattern: #"(?m)^(\h*)[*#;:]+\h+"#)
    private static let boldTagRegex = try! NSRegularExpression(pattern: #"(?i)</?(?:b|strong)\s*>"#)
    private static let blockBreakRegex = try! NSRegularExpression(pattern: #"(?i)<br\s*/?>|</(?:p|li|div)\s*>"#)
    private static let stripHTMLTagRegex = try! NSRegularExpression(pattern: #"<[a-zA-Z/][^>]*>"#)
    private static let externalLinkRegex = try! NSRegularExpression(pattern: #"\[https?://[^\s\]]+(?:\s+([^\]]+))?\]"#)
    private static let spanTagRegex = try! NSRegularExpression(pattern: #"(?i)<(\/?)span\b([^>]*)>"#)
    private static let classAttrRegex = try! NSRegularExpression(pattern: #"(?i)\sclass\s*=\s*["']([^"']*)["']"#)

    private static let asciiTokens = tokenRegex(unicode: false)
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

    private static func cleaned(_ markup: String) -> String {
        let base = withoutExtraEffectDefinitions(withoutComments(markup))
        guard !base.isEmpty else { return base }
        var hasLT = false
        var hasHeadingOrTable = false
        var hasListPrefix = false
        var hasLBracket = false
        var previous: UInt8 = 0
        // Removing a block or heading can join delimiters or expose a list marker.
        // Leave line boundaries, including Unicode newlines, to the regexes.
        for byte in base.utf8 {
            switch byte {
            case 0x3C: hasLT = true // <
            case 0x5B: hasLBracket = true // [
            case 0x3D where previous == 0x3D: hasHeadingOrTable = true // ==
            case 0x7C where previous == 0x7B: hasHeadingOrTable = true // {|
            case 0x7D, 0x2D, 0x2B:
                if previous == 0x7C { hasHeadingOrTable = true } // |} |- |+
            case 0x2A, 0x23, 0x3B, 0x3A: hasListPrefix = true // * # ; :
            default: break
            }
            previous = byte
        }
        guard hasLT || hasHeadingOrTable || hasListPrefix || hasLBracket else { return base }
        let mutable = NSMutableString(string: base)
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
        if hasLT { apply(stripBlocksRegex, "") }
        if hasHeadingOrTable || modified { apply(stripHeadingsTablesRegex, "$1") }
        if hasListPrefix { apply(stripListPrefixRegex, "$1") }
        if hasLT {
            apply(boldTagRegex, "'''")
            apply(blockBreakRegex, "\n\n")
            apply(stripHTMLTagRegex, "")
        }
        if hasLBracket { apply(externalLinkRegex, "$1") }
        return modified ? (mutable as String) : base
    }

    private static func withoutComments(_ markup: String) -> String {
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

    private static func withoutExtraEffectDefinitions(_ markup: String) -> String {
        guard markup.contains("zzw-extra-effect") else { return markup }
        let ns = markup as NSString
        let matches = spanTagRegex.matches(in: markup, options: [], range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return markup }
        var visible = ""
        visible.reserveCapacity(markup.utf8.count)
        var startLocation = 0
        var depth = 0
        for tag in matches {
            let slashRange = tag.range(at: 1)
            let isOpen = slashRange.length == 0
            if depth > 0 {
                depth += isOpen ? 1 : -1
                if depth == 0 { startLocation = tag.range.location + tag.range.length }
            } else if isOpen {
                let attrRange = tag.range(at: 2)
                guard attrRange.length > 0,
                      let classMatch = classAttrRegex.firstMatch(in: markup, options: [], range: attrRange) else {
                    continue
                }
                let classValue = ns.substring(with: classMatch.range(at: 1))
                let classes = classValue.split(whereSeparator: \.isWhitespace)
                guard classes.contains("mw-collapsible-content"), classes.contains("zzw-extra-effect") else { continue }
                if tag.range.location > startLocation {
                    visible += ns.substring(with: NSRange(location: startLocation, length: tag.range.location - startLocation))
                }
                startLocation = tag.range.location
                depth = 1
            }
        }
        if startLocation < ns.length {
            visible += ns.substring(with: NSRange(location: startLocation, length: ns.length - startLocation))
        }
        return visible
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
        private var style = StructuredMechanic.Span.Style.plain
        let variables: [Int: String]?
        private var space = false
        private var lineBreaks = 0

        init(variables: [Int: String]?) {
            self.variables = variables
        }

        mutating func append(_ slice: ArraySlice<Character>, highlighted: Bool) {
            let nextStyle: StructuredMechanic.Span.Style = highlighted ? .highlighted : .plain
            for character in Self.decodeEntities(String(slice)) {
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
            guard !text.isEmpty else { return }
            var mayMatchToken = false
            var unicode = false
            for byte in text.utf8 {
                if (0x30...0x39).contains(byte) { mayMatchToken = true }
                if byte >= 0x80 || byte == 0x27 { // Unicode word breaks also differ at apostrophes.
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
            let ns = text as NSString
            let tokens = unicode ? WikiTemplateParser.unicodeTokens : WikiTemplateParser.asciiTokens
            let matches = tokens.matches(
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
