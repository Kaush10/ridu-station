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

    /// Matches `\b([XYZ]|A%\s*\/\s*B%\s*\/\s*C%\s*\/\s*D%\s*\/\s*E%\s*\/\s*F)(?:%)` without Regex engine overhead.
    private static func findPlaceholders(in source: String) -> [(range: Range<String.Index>, slot: String)] {
        let utf8 = source.utf8
        guard utf8.contains(0x25) else { return [] } // '%'
        let scalars = source.unicodeScalars
        var results: [(range: Range<String.Index>, slot: String)] = []
        var i = utf8.startIndex
        var prevIsWord = false
        while i < utf8.endIndex {
            let b = utf8[i]
            if b < 0x80 {
                let isWord = (b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x5A)
                    || (b >= 0x61 && b <= 0x7A) || b == 0x5F
                if !prevIsWord {
                    if b == 0x58 || b == 0x59 || b == 0x5A { // X, Y, Z
                        let next = utf8.index(after: i)
                        if next < utf8.endIndex, utf8[next] == 0x25 { // '%'
                            let end = utf8.index(after: next)
                            let slot = b == 0x58 ? "X" : (b == 0x59 ? "Y" : "Z")
                            results.append((i..<end, slot))
                            i = end
                            prevIsWord = false
                            continue
                        }
                    } else if b == 0x41 { // A -> check A%\s*/\s*B%.../F%
                        if let (slotEnd, end) = matchABCDEF(in: source, from: i) {
                            results.append((i..<end, String(source[i..<slotEnd])))
                            i = end
                            prevIsWord = false
                            continue
                        }
                    }
                }
                prevIsWord = isWord
                i = utf8.index(after: i)
            } else if let scalarIndex = i.samePosition(in: scalars) {
                let props = scalars[scalarIndex].properties
                let category = props.generalCategory
                prevIsWord = props.isAlphabetic || props.numericType != nil
                    || category == .connectorPunctuation
                    || category == .nonspacingMark || category == .spacingMark || category == .enclosingMark
                i = scalars.index(after: scalarIndex)
            } else {
                i = utf8.index(after: i)
            }
        }
        return results
    }

    private static func matchABCDEF(in source: String, from start: String.Index) -> (slotEnd: String.Index, end: String.Index)? {
        let utf8 = source.utf8
        let letters: [UInt8] = [0x41, 0x42, 0x43, 0x44, 0x45, 0x46] // A..F
        var idx = start
        for step in 0..<6 {
            guard idx < utf8.endIndex, utf8[idx] == letters[step] else { return nil }
            idx = utf8.index(after: idx)
            if step < 5 {
                guard idx < utf8.endIndex, utf8[idx] == 0x25 else { return nil } // '%'
                idx = utf8.index(after: idx)
                while idx < utf8.endIndex, isASCIIOrUnicodeWhitespace(source, at: idx) {
                    idx = source.index(after: idx)
                }
                guard idx < utf8.endIndex, utf8[idx] == 0x2F else { return nil } // '/'
                idx = utf8.index(after: idx)
                while idx < utf8.endIndex, isASCIIOrUnicodeWhitespace(source, at: idx) {
                    idx = source.index(after: idx)
                }
            }
        }
        let slotEnd = idx
        guard idx < utf8.endIndex, utf8[idx] == 0x25 else { return nil } // trailing '%'
        return (slotEnd, utf8.index(after: idx))
    }

    private static func isASCIIOrUnicodeWhitespace(_ source: String, at index: String.Index) -> Bool {
        let b = source.utf8[index]
        if b < 0x80 {
            return b == 0x20 || (b >= 0x09 && b <= 0x0D)
        }
        return source[index].isWhitespace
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
