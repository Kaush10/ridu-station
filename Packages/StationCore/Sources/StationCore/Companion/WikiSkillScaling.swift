import Foundation

extension StructuredMechanic {
    func resolvingPercentages(level: Int?, values: [Int: String], core: Bool = false) -> Self {
        guard !values.isEmpty else { return self }
        let levels = level.map { [$0] } ?? values.keys.sorted()
        let pattern = /\b([XYZ]|A%\s*\/\s*B%\s*\/\s*C%\s*\/\s*D%\s*\/\s*E%\s*\/\s*F)(?:%)/
        let slots = Set(text.matches(of: pattern).map { String($0.1) }).sorted()
        guard !slots.isEmpty else { return self }
        var replacements: [String: String] = [:]
        for (offset, slot) in slots.enumerated() {
            let numbers = levels.compactMap { key -> Double? in
                guard let lines = values[key] else { return nil }
                let percentages = Self.percentages(in: lines, core: core)
                guard percentages.count == slots.count else { return nil }
                return percentages[offset]
            }
            guard numbers.count == levels.count, let low = numbers.min(), let high = numbers.max() else { continue }
            let format = FloatingPointFormatStyle<Double>.number.locale(Locale(identifier: "en_US_POSIX"))
                .precision(.fractionLength(0...3))
            replacements[slot] = low == high ? "\(low.formatted(format))%" : "\(low.formatted(format))–\(high.formatted(format))%"
        }
        return Self(paragraphs: paragraphs.map { paragraph in
            let source = paragraph.text
            var spans: [Span] = []
            var start = 0
            for token in source.matches(of: pattern) {
                guard let value = replacements[String(token.1)] else { continue }
                let lower = source.distance(from: source.startIndex, to: token.range.lowerBound)
                let upper = source.distance(from: source.startIndex, to: token.range.upperBound)
                spans.append(contentsOf: paragraph.spans(in: start..<lower))
                spans.append(Span(text: value, style: .highlighted, kind: .variable))
                start = upper
            }
            spans.append(contentsOf: paragraph.spans(in: start..<source.count))
            return Paragraph(spans: spans)
        })
    }

    private static func percentages(in column: String, core: Bool) -> [Double] {
        column.split(separator: "\n").compactMap { line in
            let cells = line.split(separator: ":", maxSplits: 1)
            guard cells.count == 2, let label = cells.first, let raw = cells.last else { return nil }
            let value = raw.trimmingCharacters(in: .whitespaces)
            guard value.hasSuffix("%") || label.contains("%") || (!core && !label.hasPrefix("Cooldown")) else { return nil }
            guard let parsed = Double(value.replacingOccurrences(of: "%", with: "").replacingOccurrences(of: ",", with: "")),
                  parsed.isFinite else { return nil }
            return parsed
        }
    }
}

private extension StructuredMechanic.Paragraph {
    func spans(in range: Range<Int>) -> [StructuredMechanic.Span] {
        var start = 0
        return spans.compactMap { span in
            let end = start + span.text.count
            let lower = max(range.lowerBound, start)
            let upper = min(range.upperBound, end)
            defer { start = end }
            guard lower < upper else { return nil }
            let text = String(span.text.dropFirst(lower - start).prefix(upper - lower))
            return StructuredMechanic.Span(text: text, style: span.style, kind: span.kind, variableIndex: span.variableIndex)
        }
    }
}
