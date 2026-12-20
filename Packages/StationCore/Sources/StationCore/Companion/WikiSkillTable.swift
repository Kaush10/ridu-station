import Foundation

struct WikiSkillTable {
    let name: String
    let type: String
    let subtype: String?
    let description: StructuredMechanic
    private let scaling: String?

    static func skills(in expansion: String) -> [WikiSkillTable] {
        expansion.components(separatedBy: #"class="skill-table-container""#).dropFirst().flatMap { table in
            let rows = WikiHTMLTable.rows(in: table)
            return zip(rows, rows.dropFirst()).compactMap { header, body -> WikiSkillTable? in
                guard header.count == 3, body.count == 1, !header[0].isHeader, !body[0].isHeader,
                      let name = EncounterWikiMarkup.text(header[0].markup),
                      let type = EncounterWikiMarkup.text(header[1].markup) else { return nil }
                let subtype = EncounterWikiMarkup.text(header[2].markup)
                let parts = body[0].markup.components(separatedBy: #"<div class="zzw-collapsible"#)
                let icon = /(?i)<span\b[^>]*\bclass="[^"]*\bzzw-icon\b[^"]*"[^>]*\btitle="([^"]+)"[^>]*>\s*\[\[(?:File|Image):[^\]]+\]\]\s*<\/span>/
                let markup = parts[0].replacing(icon) { String($0.1) }
                var description = WikiTemplateParser.structured(markup)
                if description.paragraphs.first?.text.caseInsensitiveCompare(subtype ?? type) == .orderedSame {
                    description = StructuredMechanic(paragraphs: Array(description.paragraphs.dropFirst()))
                }
                guard !description.text.isEmpty else { return nil }
                let prefix = (subtype ?? type) + ": "
                if description.text.hasPrefix(prefix) { description = description.droppingPrefix(prefix.count) }
                guard !description.paragraphs.isEmpty else { return nil }
                return WikiSkillTable(name: name.hasPrefix(prefix) ? String(name.dropFirst(prefix.count)) : name,
                                      type: type, subtype: subtype, description: description,
                                      scaling: parts.dropFirst().first)
            }
        }
    }

    var levelValues: [Int: String] {
        guard let scaling else { return [:] }
        let rows = WikiHTMLTable.rows(in: scaling)
        guard let labels = rows.first, labels.count > 1 else { return [:] }
        let levels = labels.dropFirst().compactMap { cell in
            EncounterWikiMarkup.text(cell.markup)?.wholeMatch(of: /([0-9]+)(?:\s*\(\+[0-9]+\))?/)
                .flatMap { Int($0.1) }
        }
        guard levels.count == labels.count - 1, Set(levels).count == levels.count else { return [:] }

        var values: [Int: [String]] = [:]
        for row in rows.dropFirst() {
            guard let label = EncounterWikiMarkup.text(row.first?.markup), row.count > 1 else { continue }
            let cells = row.dropFirst().flatMap { cell in Array(repeating: cell, count: min(cell.span, levels.count)) }
            guard cells.count == levels.count else { continue }
            for (level, cell) in zip(levels, cells) {
                guard let value = EncounterWikiMarkup.text(cell.markup) else { continue }
                values[level, default: []].append("\(label.replacingOccurrences(of: "\n\n", with: " ")): \(value)")
            }
        }
        return values.mapValues { $0.joined(separator: "\n") }
    }
}

enum WikiHTMLTable {
    struct Cell {
        let markup: String
        let isHeader: Bool
        let span: Int
    }

    static func rows(in markup: String) -> [[Cell]] {
        let tag = /(?i)<(\/?)(table|tr|th|td)\b([^>]*)>/
        var depth = 0
        var rows: [[Cell]] = []
        var row: [Cell] = []
        var cell: (start: String.Index, header: Bool, span: Int)?

        func finishCell(at end: String.Index) {
            guard let opened = cell else { return }
            row.append(Cell(markup: String(markup[opened.start..<end]), isHeader: opened.header, span: opened.span))
            cell = nil
        }

        func finishRow(at end: String.Index) {
            finishCell(at: end)
            if !row.isEmpty { rows.append(row) }
            row = []
        }

        for match in markup.matches(of: tag) {
            let closing = !match.1.isEmpty
            let name = match.2.lowercased()
            if name == "table" {
                if closing {
                    if depth == 1 {
                        finishRow(at: match.range.lowerBound)
                        break
                    }
                    if depth > 0 { depth -= 1 }
                } else {
                    depth += 1
                }
            } else if depth == 1, name == "tr" {
                finishRow(at: match.range.lowerBound)
            } else if depth == 1, name == "td" || name == "th" {
                finishCell(at: match.range.lowerBound)
                if !closing {
                    let span = match.3.firstMatch(of: /(?i)\bcolspan\s*=\s*["']?([0-9]+)/)
                        .flatMap { Int($0.1) } ?? 1
                    cell = (match.range.upperBound, name == "th", max(1, span))
                }
            }
        }
        return rows
    }
}

extension MediaWikiClient {
    func expand(_ template: WikiTemplateParser.Template, defaultSubject: String? = nil) async throws -> String {
        let subject = template[1].flatMap { $0.isEmpty ? nil : $0 } ?? defaultSubject
        guard let subject, !subject.isEmpty,
              !subject.contains(where: { "{}[]|\r\n".contains($0) }) else { return "" }
        return try await expand("{{\(template.name)|\(subject)}}")
    }
}
