import Foundation

public struct WikiLore: Hashable, Codable, Sendable {
    public let pullQuote: StructuredMechanic.Paragraph
    public let body: StructuredMechanic
    public let closingQuote: StructuredMechanic.Paragraph?
    public let attribution: String?

    init?(_ text: StructuredMechanic, attribution: String? = nil) {
        guard let first = text.paragraphs.first else { return nil }
        pullQuote = first
        self.attribution = attribution
        var remaining = Array(text.paragraphs.dropFirst())
        if let last = remaining.last, last.text.wholeMatch(of: /(?:"[^\n]+"|“[^\n]+”)/) != nil {
            closingQuote = remaining.removeLast()
        } else {
            closingQuote = nil
        }
        body = StructuredMechanic(paragraphs: remaining)
    }

    init?(markup: String) {
        if let description = WikiTemplateParser.templates(in: markup, named: "Description").first {
            self.init(description)
        } else {
            self.init(WikiTemplateParser.structured(markup))
        }
    }

    init?(_ description: WikiTemplateParser.Template) {
        self.init(WikiTemplateParser.structured(description[1] ?? ""),
                  attribution: EncounterWikiMarkup.text(description["quote"]))
    }
}
