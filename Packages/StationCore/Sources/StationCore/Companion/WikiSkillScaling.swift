import Foundation

extension StructuredMechanic {
    private static let percentFormat = FloatingPointFormatStyle<Double>.number
        .locale(Locale(identifier: "en_US_POSIX"))
        .precision(.fractionLength(0...3))

    func resolvingPercentages(level: Int?, values: [Int: String], core: Bool = false) -> Self {
        guard !values.isEmpty else { return self }
        let levels = level.map { [$0] } ?? values.keys.sorted()
        var slotSet: Set<String> = []
        var paragraphMatches: [[(range: Range<String.Index>, slot: String)]] = []
        paragraphMatches.reserveCapacity(paragraphs.count)
        for paragraph in paragraphs {
            let source = paragraph.text
            let matches = Self.findPlaceholders(in: source)
            for match in matches { slotSet.insert(match.slot) }
            paragraphMatches.append(matches)
        }
        guard !slotSet.isEmpty else { return self }
        let slots = slotSet.sorted()
        let slotCount = slots.count

        // Parse each level's percentages once instead of once per slot.
        var parsedLevels: [[Double]] = []
        parsedLevels.reserveCapacity(levels.count)
        var allLevelsValid = true
        for key in levels {
            guard let lines = values[key] else { allLevelsValid = false; break }
            let pcts = Self.percentages(in: lines, core: core)
            guard pcts.count == slotCount else { allLevelsValid = false; break }
            parsedLevels.append(pcts)
        }
        guard allLevelsValid, !parsedLevels.isEmpty else { return self }

        var replacements: [String: String] = [:]
        replacements.reserveCapacity(slotCount)
        for (offset, slot) in slots.enumerated() {
            var low = parsedLevels[0][offset]
            var high = low
            for idx in 1..<parsedLevels.count {
                let v = parsedLevels[idx][offset]
                if v < low { low = v }
                if v > high { high = v }
            }
            replacements[slot] = low == high
                ? "\(low.formatted(Self.percentFormat))%"
                : "\(low.formatted(Self.percentFormat))–\(high.formatted(Self.percentFormat))%"
        }

        return Self(paragraphs: zip(paragraphs, paragraphMatches).map { paragraph, matches in
            guard !matches.isEmpty else { return paragraph }
            let source = paragraph.text
            var spans: [Span] = []
            spans.reserveCapacity(paragraph.spans.count + matches.count)
            var cursor = ParagraphSpanCursor(paragraph: paragraph, source: source)
            var pos = source.startIndex
            for match in matches {
                guard let value = replacements[match.slot] else { continue }
                cursor.appendSpans(from: pos, to: match.range.lowerBound, into: &spans)
                spans.append(Span(text: value, style: .highlighted, kind: .variable))
                cursor.advance(to: match.range.upperBound)
                pos = match.range.upperBound
            }
            cursor.appendSpans(from: pos, to: source.endIndex, into: &spans)
            return Paragraph(spans: spans)
        })
    }

    private static func findPlaceholders(in source: String) -> [(range: Range<String.Index>, slot: String)] {
        let utf8 = source.utf8
        guard utf8.contains(0x25) else { return [] } // '%'
        var results: [(range: Range<String.Index>, slot: String)] = []
        for i in utf8.indices {
            let byte = utf8[i]
            guard byte == 0x41 || (0x58...0x5A).contains(byte) else { continue }
            let percent = utf8.index(after: i)
            guard percent < utf8.endIndex, utf8[percent] == 0x25 else { continue }
            let end = utf8.index(after: percent)
            // Simple X/Y/Z slots dominate. Let Swift handle contextual word breaks, extended graphemes
            // and the compound A…F slot, including whitespace between its parts.
            if byte == 0x41 || (end < utf8.endIndex && utf8[end] >= 0x80) {
                return unicodePlaceholders(in: source)
            }
            if i != utf8.startIndex {
                switch utf8[utf8.index(before: i)] {
                case 0x30...0x39, 0x41...0x5A, 0x61...0x7A, 0x5F: continue
                case 0x20, 0x09...0x0D, 0x25, 0x28, 0x2B, 0x2D, 0x2F: break
                default: return unicodePlaceholders(in: source)
                }
            }
            results.append((i..<end, byte == 0x58 ? "X" : (byte == 0x59 ? "Y" : "Z")))
        }
        return results
    }

    private static func unicodePlaceholders(in source: String) -> [(range: Range<String.Index>, slot: String)] {
        let pattern = /\b([XYZ]|A%\s*\/\s*B%\s*\/\s*C%\s*\/\s*D%\s*\/\s*E%\s*\/\s*F)%/
        return source.matches(of: pattern).map { ($0.range, String($0.1)) }
    }

    private static func percentages(in column: String, core: Bool) -> [Double] {
        var result: [Double] = []
        for line in column.split(separator: "\n") {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let label = line[..<colon]
            let raw = line[line.index(after: colon)...]
            let value = trimSpaces(raw)
            guard value.hasSuffix("%") || label.contains("%") || (!core && !label.hasPrefix("Cooldown")) else { continue }
            let numeric = value.hasSuffix("%") ? value.dropLast() : value
            let parsed: Double?
            if numeric.contains(",") || numeric.contains("%") {
                parsed = Double(numeric.replacingOccurrences(of: "%", with: "").replacingOccurrences(of: ",", with: ""))
            } else {
                parsed = Double(numeric)
            }
            guard let parsed, parsed.isFinite else { continue }
            result.append(parsed)
        }
        return result
    }

    private static func trimSpaces(_ sub: Substring) -> Substring {
        var start = sub.startIndex
        var end = sub.endIndex
        while start < end && sub[start].isWhitespace { start = sub.index(after: start) }
        while end > start {
            let prev = sub.index(before: end)
            if sub[prev].isWhitespace { end = prev } else { break }
        }
        return sub[start..<end]
    }
}

private struct ParagraphSpanCursor {
    let spans: [StructuredMechanic.Span]
    let source: String
    var spanIndex = 0
    /// Start index of `spans[spanIndex]` within `source` (measured in UTF-8 offset).
    var spanUTF8Start = 0

    init(paragraph: StructuredMechanic.Paragraph, source: String) {
        self.spans = paragraph.spans
        self.source = source
    }

    mutating func advance(to index: String.Index) {
        let targetUTF8 = source.utf8.distance(from: source.startIndex, to: index)
        while spanIndex < spans.count {
            let spanEnd = spanUTF8Start + spans[spanIndex].text.utf8.count
            if spanEnd <= targetUTF8 {
                spanUTF8Start = spanEnd
                spanIndex += 1
            } else {
                break
            }
        }
    }

    mutating func appendSpans(from lowerIndex: String.Index, to upperIndex: String.Index,
                              into out: inout [StructuredMechanic.Span]) {
        guard lowerIndex < upperIndex else { return }
        let lowerUTF8 = source.utf8.distance(from: source.startIndex, to: lowerIndex)
        let upperUTF8 = source.utf8.distance(from: source.startIndex, to: upperIndex)
        while spanIndex < spans.count {
            let span = spans[spanIndex]
            let spanLen = span.text.utf8.count
            let spanEnd = spanUTF8Start + spanLen
            if spanEnd <= lowerUTF8 {
                spanUTF8Start = spanEnd
                spanIndex += 1
                continue
            }
            if spanUTF8Start >= upperUTF8 { break }
            let sliceStart = max(lowerUTF8, spanUTF8Start) - spanUTF8Start
            let sliceEnd = min(upperUTF8, spanEnd) - spanUTF8Start
            if sliceStart == 0 && sliceEnd == spanLen {
                out.append(span)
            } else if sliceStart < sliceEnd {
                let utf8 = span.text.utf8
                let a = utf8.index(utf8.startIndex, offsetBy: sliceStart)
                let b = utf8.index(utf8.startIndex, offsetBy: sliceEnd)
                out.append(StructuredMechanic.Span(text: String(span.text[a..<b]), style: span.style,
                                                   kind: span.kind, variableIndex: span.variableIndex))
            }
            if spanEnd <= upperUTF8 {
                spanUTF8Start = spanEnd
                spanIndex += 1
            } else {
                break
            }
        }
    }
}
