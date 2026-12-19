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
        let document = Document(withoutComments(markup))
        return document.groups.keys.sorted().compactMap { index in
            guard let group = document.groups[index], group.kind == .template, let field = group.fields.first else { return nil }
            let title = document.text(field.range)
            guard key(title) == key(name) else { return nil }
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
        let source = variables == nil ? markup : markup.replacing(/(\(var[1-9][0-9]*\))(\}\})%/) {
            "\($0.1)%\($0.2)"
        }
        let document = Document(cleaned(source))
        var builder = ParagraphBuilder(variables: variables)
        document.render(0..<document.characters.count, highlighted: false, depth: 0, into: &builder)
        builder.finishParagraph()
        return StructuredMechanic(paragraphs: builder.paragraphs)
    }

    private static func key(_ text: String) -> String {
        text.replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func cleaned(_ markup: String) -> String {
        withoutExtraEffectDefinitions(withoutComments(markup))
            .replacingOccurrences(of: #"(?is)<(ref|script|style|gallery)\b[^>]*?(?:/>|>.*?</\1\s*>)"#,
                                    with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?im)^\h*(?:={2,}\h*(.*?)\h*={2,}|\{\|[^\n]*|\|\}|\|[-+][^\n]*)\h*$"#,
                                  with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"(?m)^(\h*)[*#;:]+\h+"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)</?(?:b|strong)\s*>"#, with: "'''", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)<br\s*/?>|</(?:p|li|div)\s*>"#, with: "\n\n", options: .regularExpression)
            .replacingOccurrences(of: #"<[a-zA-Z/][^>]*>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\[https?://[^\s\]]+(?:\s+([^\]]+))?\]"#, with: "$1", options: .regularExpression)
    }

    private static func withoutComments(_ markup: String) -> String {
        markup.replacingOccurrences(of: #"(?s)<!--.*?(?:-->|$)"#, with: "", options: .regularExpression)
    }

    private static func withoutExtraEffectDefinitions(_ markup: String) -> String {
        guard markup.contains("zzw-extra-effect") else { return markup }
        var visible = ""
        var start = markup.startIndex
        var depth = 0
        for tag in markup.matches(of: /(?i)<(\/?)span\b([^>]*)>/) {
            if depth > 0 {
                depth += tag.1.isEmpty ? 1 : -1
                if depth == 0 { start = tag.range.upperBound }
            } else if tag.1.isEmpty,
                      let attribute = tag.2.firstMatch(of: /(?i)\sclass\s*=\s*["']([^"']*)["']/) {
                let classes = attribute.1.split(whereSeparator: \.isWhitespace)
                guard classes.contains("mw-collapsible-content"), classes.contains("zzw-extra-effect") else { continue }
                visible += markup[start..<tag.range.lowerBound]
                start = tag.range.lowerBound
                depth = 1
            }
        }
        visible += markup[start...]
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
            if !text.isEmpty {
                let tokens = /\(var([1-9][0-9]*)\)(%)?|\b(\d+(?:[,.]\d+)*(?:\/\d+(?:[,.]\d+)*)*(?:%|s\b|\h+Performance Points\b)?)(?![\p{L}\d])/
                var start = text.startIndex
                for token in text.matches(of: tokens) {
                    if token.1 != nil, variables == nil { continue }
                    if start < token.range.lowerBound {
                        spans.append(.init(text: String(text[start..<token.range.lowerBound]), style: style))
                    }
                    if let id = token.1.flatMap({ Int($0) }) {
                        let value = variables?[id] ?? "?"
                        let suffix = value.hasSuffix("%") ? "" : String(token.2 ?? "")
                        spans.append(.init(text: value + suffix, style: .highlighted, kind: .variable, variableIndex: id))
                    } else {
                        spans.append(.init(text: String(token.0), style: style, kind: .fixed))
                    }
                    start = token.range.upperBound
                }
                if start < text.endIndex {
                    spans.append(.init(text: String(text[start...]), style: style))
                }
                text = ""
            }
        }

        private static func decodeEntities(_ text: String) -> String {
            let named: [Substring: String] = [
                "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
                "ndash": "–", "mdash": "—", "times": "×", "minus": "−", "hellip": "…",
                "ldquo": "“", "rdquo": "”", "lsquo": "‘", "rsquo": "’",
            ]
            var decoded = ""
            var end = text.startIndex
            for match in text.matches(of: /&(#x[0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+);/) {
                decoded += text[end..<match.range.lowerBound]
                let entity = match.1
                let number = entity.hasPrefix("#x") ? UInt32(entity.dropFirst(2), radix: 16)
                    : entity.hasPrefix("#") ? UInt32(entity.dropFirst()) : nil
                decoded += named[entity] ?? number.flatMap(UnicodeScalar.init).map(String.init) ?? String(match.0)
                end = match.range.upperBound
            }
            decoded += text[end...]
            return decoded
        }
    }
}
