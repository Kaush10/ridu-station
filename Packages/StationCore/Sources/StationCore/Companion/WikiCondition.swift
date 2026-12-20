import Foundation

public struct WikiCondition: Hashable, Codable, Sendable {
    public enum Match: Hashable, Codable, Sendable {
        case faction(String)
        case specialties([Specialty])
    }

    public let text: String
    public let match: Match?
    public let minimumCounts: [Int]

    public func ownedCount(in roster: AgentRoster, catalog: PublicCatalog) -> Int? {
        guard let match else { return nil }
        return roster.ownedIDs.compactMap(catalog.agent).count { agent in
            switch match {
            case .faction(let faction): agent.faction == faction
            case .specialties(let specialties): specialties.contains(agent.specialty)
            }
        }
    }

    static func split(_ mechanic: StructuredMechanic, activation: Bool = false) -> (Self?, StructuredMechanic) {
        guard let first = mechanic.paragraphs.first else { return (nil, mechanic) }
        let text = first.text
        let colon = text.firstMatch(of: /^(?i:when|if)\b[^:]+:/)
        let activationLine = activation && text.hasSuffix(":")
            && text.localizedCaseInsensitiveContains("to activate")
        let squad = text.firstMatch(of: /^(?i:if there (?:are|is))\b[^,]+(?i:in your squad),/)
        guard let prefix = (colon ?? squad).map({ String($0.0) }) ?? (activationLine ? text : nil)
        else { return (nil, mechanic) }
        let label = String(prefix.dropLast())
        let counts = label.firstMatch(of: /\b([1-9][0-9]*(?:\/[1-9][0-9]*)*)\s/)
            .map { $0.1.split(separator: "/").compactMap { Int($0) } } ?? []
        return (Self(text: label, match: qualification(in: label), minimumCounts: counts.isEmpty ? [1] : counts),
                mechanic.droppingPrefix(prefix.count))
    }

    private static func qualification(in label: String) -> Match? {
        let specialties: [Specialty] = [.attack, .stun, .anomaly, .support, .defense, .rupture, .armorer]
        let selected = specialties.filter { specialty in
            label.split(whereSeparator: { !$0.isLetter }).contains { $0.caseInsensitiveCompare(specialty.rawValue) == .orderedSame }
        }
        if !selected.isEmpty, !label.localizedCaseInsensitiveContains("same attribute") { return .specialties(selected) }
        let faction = label.firstMatch(of: /\b[1-9][0-9]*\s+(.+?)\s+(?i:agents?|characters?)\b/).map { String($0.1) }
        return faction.map(Match.faction)
    }
}

extension StructuredMechanic {
    func droppingPrefix(_ count: Int) -> Self {
        guard count > 0, let first = paragraphs.first, !first.spans.isEmpty else { return self }
        var remaining = count
        var spans: [Span] = []
        for span in first.spans {
            if remaining >= span.text.count {
                remaining -= span.text.count
                continue
            }
            let suffix = span.text.dropFirst(remaining)
            let text = spans.isEmpty ? String(suffix.drop(while: \.isWhitespace)) : String(suffix)
            if !text.isEmpty {
                spans.append(.init(text: text, style: span.style, kind: span.kind, variableIndex: span.variableIndex))
            }
            remaining = 0
        }
        return Self(paragraphs: (spans.isEmpty ? [] : [.init(spans: spans)]) + paragraphs.dropFirst())
    }
}
