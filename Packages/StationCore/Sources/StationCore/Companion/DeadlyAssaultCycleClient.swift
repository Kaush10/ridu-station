import Foundation

public struct CycleBuff: Equatable, Codable, Sendable {
    public let name: String
    public let description: StructuredMechanic
    public let iconURL: URL?

    public var condition: WikiCondition? { WikiCondition.split(description).0 }
    public var effect: StructuredMechanic { WikiCondition.split(description).1 }
}

public struct DeadlyAssaultStageBrief: Hashable, Codable, Sendable {
    public enum Mode: String, Codable, Sendable {
        case trial
        case adversity
    }

    public let mode: Mode
    public fileprivate(set) var bossName: String
    // Keep the matched combat rules without retaining the revealed name on a masked card.
    fileprivate(set) var maskedMatchup: BossMatchupProfile?
    public let enemyLevel: Int
    public let weaknesses: [Attribute]
    public let resistances: [Attribute]
    public let suggestedSpecialty: Specialty?
    public let stageMechanic: StructuredMechanic
    public let performanceRule: StructuredMechanic
    public let targetScores: [Int]

    public var stageHeadline: String? {
        guard let text = stageMechanic.paragraphs.first?.text else { return nil }
        return text.firstMatch(of: /^.*?[.!?](?=\s|$)/).map { String($0.0) } ?? text
    }

    static func trialNumbers(in stages: [Self]) -> [Self: Int] {
        let trials = stages.filter { $0.mode == .trial }
        return Dictionary(trials.enumerated().map { ($0.element, $0.offset + 1) },
                          uniquingKeysWith: { first, _ in first })
    }
}

public struct DeadlyAssaultCycleBrief: Equatable, Codable, Sendable {
    public let cycleId: String
    public let startsAt: Date
    public let endsAt: Date
    public let artworkURL: URL?
    public let selectableBuffs: [CycleBuff]
    public let stages: [DeadlyAssaultStageBrief]
    public let savedAt: Date?
}

extension DeadlyAssaultCycleBrief {
    public func countdown(at now: Date, region: ServerRegion) -> String {
        Self.countdown(endingAt: endsAt, at: now, region: region)
    }

    private static let weekdayCaps = ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"]

    static func countdown(endingAt endsAt: Date, at now: Date, region: ServerRegion) -> String {
        let shifted = endsAt.timeIntervalSince1970 + Double(region.utcOffsetSeconds)
        let end: String
        if shifted.isFinite, shifted >= -62_135_596_800, shifted < 253_402_300_800 {
            let secs = Int64(shifted.rounded(.down))
            var dayIndex = Int(secs / 86_400)
            var secOfDay = Int(secs % 86_400)
            if secOfDay < 0 {
                secOfDay += 86_400
                dayIndex -= 1
            }
            let weekday = GameDay(index: dayIndex).weekdayFromMonday
            let hour = secOfDay / 3600
            let minute = (secOfDay % 3600) / 60
            let hh = hour < 10 ? "0\(hour)" : "\(hour)"
            let mm = minute < 10 ? "0\(minute)" : "\(minute)"
            end = "\(Self.weekdayCaps[weekday]) \(hh):\(mm)"
        } else {
            end = CachedFormatters.shared.date(endsAt, format: "EEE HH:mm", locale: Locale(identifier: "en_US_POSIX"),
                                               timeZone: region.timeZone).uppercased()
        }
        guard now < endsAt else { return "ENDED \(end)" }
        let rawMinutes = endsAt.timeIntervalSince(now) / 60
        let minutes: Int
        if rawMinutes.isNaN || rawMinutes <= 0 {
            minutes = 0
        } else if !rawMinutes.isFinite || rawMinutes >= Double(Int.max) {
            minutes = Int.max
        } else {
            minutes = Int(rawMinutes)
        }
        let hours = minutes / 60
        let duration = hours >= 24 ? "\(hours / 24)D \(hours % 24)H" : "\(hours)H \(minutes % 60)M"
        return "ENDS \(end) · \(duration)"
    }

    /// HoYoLAB can mask a story boss or return only some of the trial runs.
    public func matchingStages(_ cards: [(name: String, weaknesses: [Attribute])], mode: DeadlyAssaultStageBrief.Mode,
                               catalog: CatalogEndgame) -> [DeadlyAssaultStageBrief?] {
        let stages = stages.filter { $0.mode == mode }
        func identity(_ name: String) -> String {
            let key = CatalogEndgame.Boss.key(name)
            let boss = catalog.boss(forKey: key) ?? PublicCatalog.bundled.endgame.boss(forKey: key)
            return TeamCombatCatalog.bossKey(boss?.name ?? name)
        }
        var matches = Array<DeadlyAssaultStageBrief?>(repeating: nil, count: cards.count)
        var remaining = Set(stages.indices)
        for (index, card) in cards.enumerated() {
            let key = identity(card.name)
            if !key.isEmpty, let slot = stages.indices.first(where: { remaining.contains($0) && identity(stages[$0].bossName) == key }) {
                matches[index] = stages[slot]
                remaining.remove(slot)
            }
        }
        for (index, card) in cards.enumerated() where matches[index] == nil {
            guard catalog.boss(named: card.name) == nil && PublicCatalog.bundled.endgame.boss(named: card.name) == nil else { continue }
            let compatible = remaining.filter { card.weaknesses.isEmpty || !Set(stages[$0].weaknesses).isDisjoint(with: card.weaknesses) }
            let slot = compatible.contains(index) ? index : compatible.count == 1 ? compatible.first : nil
            if let slot {
                matches[index] = stages[slot]
                remaining.remove(slot)
            }
        }
        for (index, card) in cards.enumerated() {
            guard var match = matches[index],
                  CatalogEndgame.containsTripleQuestionMark(CatalogEndgame.Boss.key(card.name)),
                  !CatalogEndgame.containsTripleQuestionMark(CatalogEndgame.Boss.key(match.bossName)) else { continue }
            match.maskedMatchup = TeamScoringEngine().boss(named: match.bossName)
            match.bossName = card.name
            matches[index] = match
        }
        return matches
    }
}

public enum EncounterWikiError: Error, Equatable, Sendable {
    case invalidCycleID(String)
    case missingArticle(String)
    case malformedArticle(String)
}

public struct DeadlyAssaultCycleClient: Sendable {
    private static let titlePrefix = "Deadly Assault/"
    private let wiki: MediaWikiClient
    private let rotations: CompanionCache<[String]>
    private let cycles: CompanionCache<CycleData>
    private let now: @Sendable () -> Date

    public init(session: URLSession = .shared, apiURL: URL? = nil,
                cacheDirectory: URL = .cachesDirectory.appending(path: "StationCore", directoryHint: .isDirectory),
                now: @escaping @Sendable () -> Date = { Date() }) {
        wiki = MediaWikiClient(session: session, apiURL: apiURL ?? MediaWikiClient.apiURL)
        rotations = CompanionCache(directory: cacheDirectory, namespace: "assault-rotations", freshFor: 3_600, now: now)
        cycles = CompanionCache(directory: cacheDirectory, namespace: "assault-cycles", freshFor: 86_400, now: now)
        self.now = now
    }

    public func cycle(id: String, on region: ServerRegion = .asia) async throws -> DeadlyAssaultCycleBrief {
        guard EncounterWikiMarkup.cycleDay(id) != nil else { throw EncounterWikiError.invalidCycleID(id) }
        let cached = try await cycles.entry(for: "\(wiki.apiURL.absoluteString)|\(id)", staleWhileRevalidate: true) {
            try await loadCycle(id: id)
        }
        try Task.checkCancellation()
        return cached.value.brief(on: region, savedAt: cached.fetchedAt)
    }

    public func currentCycle(on region: ServerRegion = .asia, at instant: Date? = nil) async throws -> DeadlyAssaultCycleBrief? {
        let instant = instant ?? now()
        for id in try await rotationIDs(limit: 8) {
            try Task.checkCancellation()
            // UTC+14 is the earliest a Wiki calendar day can start.
            if let day = EncounterWikiMarkup.cycleDay(id),
               EncounterWikiMarkup.earliestCycleStartEpoch(for: day) > instant.timeIntervalSince1970 {
                continue
            }
            guard let brief = try await availableCycle(id: id, on: region) else { continue }
            if instant < brief.startsAt { continue }
            if instant < brief.endsAt { return brief }
            return nil
        }
        return nil
    }

    public func recentCycles(limit: Int = 6, on region: ServerRegion = .asia) async throws -> [DeadlyAssaultCycleBrief] {
        guard limit > 0 else { return [] }
        var briefs: [DeadlyAssaultCycleBrief] = []
        for id in try await rotationIDs(limit: min(limit, 499) + 1) {
            try Task.checkCancellation()
            if let brief = try await availableCycle(id: id, on: region) {
                briefs.append(brief)
            }
            if briefs.count == limit { break }
        }
        return briefs
    }

    private func availableCycle(id: String, on region: ServerRegion) async throws -> DeadlyAssaultCycleBrief? {
        do {
            return try await cycle(id: id, on: region)
        } catch EncounterWikiError.missingArticle(_), EncounterWikiError.malformedArticle(_) {
            return nil
        }
    }

    private func rotationIDs(limit: Int) async throws -> [String] {
        let pageSize = max(limit, 20)
        let ids = try await rotations.value(for: "\(wiki.apiURL.absoluteString)|\(pageSize)", staleWhileRevalidate: true) {
            let titles = try await wiki.categoryMembers("Category:Deadly Assault", limit: pageSize, newestFirst: true)
            let ids = titles.compactMap { title -> String? in
                guard title.hasPrefix(Self.titlePrefix) else { return nil }
                let id = String(title.dropFirst(Self.titlePrefix.count))
                return EncounterWikiMarkup.cycleDay(id) == nil ? nil : id
            }
            guard !ids.isEmpty else { throw CatalogError.malformed }
            return Set(ids).sorted(by: >)
        }
        return Array(ids.prefix(limit))
    }

    private func loadCycle(id: String) async throws -> CycleData {
        let title = Self.titlePrefix + id
        guard let article = try await wiki.article(title) else {
            throw EncounterWikiError.missingArticle(title)
        }
        let sections = EncounterWikiMarkup.sections(in: article.markup)
        let infobox = WikiTemplateParser.templates(in: article.markup, named: "Event Infobox").first
        let stages = sections.flatMap { section in
            let mode: DeadlyAssaultStageBrief.Mode = section.heading.lowercased().hasPrefix("adversity") ? .adversity : .trial
            return WikiTemplateParser.templates(in: section.body, named: "Deadly Assault Stage")
                .compactMap { Self.stage($0, mode: mode) }
        }
        guard let infobox, let window = EncounterWikiMarkup.window(in: infobox), !stages.isEmpty
        else { throw EncounterWikiError.malformedArticle(article.title) }

        let buffSection = sections.first { $0.heading.caseInsensitiveCompare("Buffs") == .orderedSame }?.body ?? ""
        let buffs = try await loadBuffs(in: buffSection)
        let artworkURL = try? await wiki.imageURL(infobox["image"])
        try Task.checkCancellation()
        return CycleData(id: id, window: window, artworkURL: artworkURL, selectableBuffs: buffs, stages: stages)
    }

    private static func stage(_ template: WikiTemplateParser.Template, mode: DeadlyAssaultStageBrief.Mode)
        -> DeadlyAssaultStageBrief? {
        guard let boss = EncounterWikiMarkup.text(template["enemy"]),
              let level = template["enemylv"].flatMap({ Int($0) }), level > 0 else { return nil }
        let mechanics = template.parameters.compactMap { key, value -> (Int, StructuredMechanic)? in
            guard key.hasPrefix("mechanics"), let number = Int(key.dropFirst("mechanics".count)) else { return nil }
            let mechanic = WikiTemplateParser.structured(value)
            return mechanic.text.isEmpty ? nil : (number, mechanic)
        }.sorted { $0.0 < $1.0 }.map { $0.1 }
        let performance = mechanics.last.flatMap { mechanic -> StructuredMechanic? in
            let text = mechanic.text.lowercased()
            return text.contains("performance point") || text.contains("performance score") ? mechanic : nil
        }
        let stageMechanics = performance == nil ? mechanics[...] : mechanics.dropLast()
        let targets = (1...3).compactMap { template["target\($0)"].flatMap(Self.targetScore) }
        return DeadlyAssaultStageBrief(
            mode: mode, bossName: boss, enemyLevel: level,
            weaknesses: EncounterWikiMarkup.attributes(template["weakness"]),
            resistances: EncounterWikiMarkup.attributes(template["resistance"]),
            suggestedSpecialty: specialty(in: template["suggspec"]),
            stageMechanic: StructuredMechanic(paragraphs: stageMechanics.flatMap(\.paragraphs)),
            performanceRule: performance ?? StructuredMechanic(paragraphs: []), targetScores: targets
        )
    }

    private static func specialty(in markup: String?) -> Specialty? {
        guard let markup, !markup.isEmpty else { return nil }
        let icons = WikiTemplateParser.templates(in: markup, named: "Icon").compactMap { $0[1] }
        let text = WikiTemplateParser.structured(markup).text
        let known: [Specialty] = [.attack, .stun, .anomaly, .support, .defense, .rupture, .armorer]
        return known.first { specialty in
            icons.contains(specialty.rawValue) ||
                text.range(of: "\\b" + specialty.rawValue + "\\b", options: [.regularExpression, .caseInsensitive]) != nil
        }
    }

    private static func targetScore(_ markup: String) -> Int? {
        let text = WikiTemplateParser.structured(markup).text
        guard let range = text.range(of: #"[0-9][0-9,]*"#, options: .regularExpression) else { return nil }
        return Int(text[range].filter(\.isNumber))
    }

    private func loadBuffs(in markup: String) async throws -> [CycleBuff] {
        var buffs: [CycleBuff] = []
        for row in markup.components(separatedBy: "\n|-") {
            try Task.checkCancellation()
            let icon = WikiTemplateParser.templates(in: row, named: "Icon").first
            let file = icon?["customfile"] ?? (icon?["file"] ?? icon?[1]).map { "Icon \($0).png" }
            let name: String
            let description: String
            if let effect = WikiTemplateParser.templates(in: row, named: "Special Effect").first,
               let effectName = EncounterWikiMarkup.text(effect[1]) {
                name = effectName
                let expanded = try await wiki.expand("{{Special Effect|\(effectName)}}")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if expanded == "Invalid Input" || expanded.hasPrefix("No data found for '") {
                    description = ""
                } else {
                    description = expanded.replacingOccurrences(of: #"(?is)<big\b[^>]*>.*?</big\s*>"#,
                                                                  with: "", options: .regularExpression)
                }
            } else {
                let columns = row.components(separatedBy: "||")
                guard columns.count >= 3, let label = EncounterWikiMarkup.text(columns[1]) else { continue }
                name = label
                description = columns.dropFirst(2).joined(separator: "||")
                    .components(separatedBy: "\n|}").first ?? ""
            }
            let iconURL: URL?
            do {
                iconURL = try await wiki.imageURL(file)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                try Task.checkCancellation()
                iconURL = nil
            }
            buffs.append(CycleBuff(name: name, description: WikiTemplateParser.structured(description), iconURL: iconURL))
        }
        return buffs
    }
}

private struct CycleData: Codable, Sendable {
    let id: String
    let window: EventWindow
    let artworkURL: URL?
    let selectableBuffs: [CycleBuff]
    let stages: [DeadlyAssaultStageBrief]

    func brief(on region: ServerRegion, savedAt: Date) -> DeadlyAssaultCycleBrief {
        let interval = window.interval(on: region)
        return DeadlyAssaultCycleBrief(cycleId: id, startsAt: interval.start, endsAt: interval.end,
                                     artworkURL: artworkURL, selectableBuffs: selectableBuffs, stages: stages,
                                     savedAt: savedAt)
    }
}

enum EncounterWikiMarkup {
    struct Section {
        let heading: String
        let level: Int
        var body: String
    }

    static let baseAttributes: [Attribute] = [.physical, .fire, .ice, .electric, .ether]

    static func cycleDay(_ id: String) -> GameDay? {
        guard id.range(of: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}$"#, options: .regularExpression) != nil else { return nil }
        return GameDay(id)
    }

    /// UTC+14 is the earliest a Wiki calendar day can start.
    static func earliestCycleStartEpoch(for day: GameDay) -> TimeInterval {
        Double(day.index) * 86_400 - 14 * 3_600
    }

    static func window(in infobox: WikiTemplateParser.Template) -> EventWindow? {
        guard let start = eventTime(infobox["time_start"], offset: infobox["time_start_offset"]),
              let end = eventTime(infobox["time_end"], offset: infobox["time_end_offset"])
        else { return nil }
        return EventWindow(start: start, end: end)
    }

    private static func eventTime(_ rawTime: String?, offset: String?) -> EventTime? {
        guard let rawTime,
              rawTime.range(of: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}[ T][0-9]{2}:[0-9]{2}:[0-9]{2}$"#,
                            options: .regularExpression) != nil,
              let wall = EventTime.WallClock(rawTime)
        else { return nil }
        guard let offset, !offset.isEmpty else { return .serverLocal(wall) }
        let zone = offset.uppercased()
        if zone == "UTC" || zone == "GMT" { return .instant(wall.instant(atUTCOffset: 0)) }
        guard zone.range(of: #"^(UTC|GMT)[+-][0-9]{1,2}(:[0-5][0-9])?$"#, options: .regularExpression) != nil
        else { return nil }
        let parts = zone.dropFirst(4).split(separator: ":")
        guard let hour = parts.first.flatMap({ Int($0) }) else { return nil }
        let minute = parts.dropFirst().first.flatMap { Int($0) } ?? 0
        guard hour * 60 + minute <= 14 * 60 else { return nil }
        let sign = zone.dropFirst(3).first == "-" ? -1 : 1
        return .instant(wall.instant(atUTCOffset: sign * (hour * 60 + minute) * 60))
    }

    static func sections(in markup: String) -> [Section] {
        var sections = [Section(heading: "", level: 0, body: "")]
        for line in markup.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            let opening = trimmed.prefix { $0 == "=" }.count
            let closing = trimmed.reversed().prefix { $0 == "=" }.count
            if (2...6).contains(opening), opening == closing, trimmed.count > opening + closing {
                let heading = trimmed.dropFirst(opening).dropLast(closing).trimmingCharacters(in: .whitespaces)
                sections.append(Section(heading: heading, level: opening, body: ""))
            } else {
                sections[sections.count - 1].body.append(contentsOf: line)
                sections[sections.count - 1].body.append("\n")
            }
        }
        return sections
    }

    static func text(_ markup: String?) -> String? {
        guard let markup else { return nil }
        let value = WikiTemplateParser.structured(markup).text.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    static func attributes(_ markup: String?) -> [Attribute] {
        guard let markup else { return [] }
        let value = WikiTemplateParser.templates(in: markup, named: "Attribute").first?[1] ?? markup
        let attributes = baseAttributes + [.wind]
        return value.split(whereSeparator: { ",;/".contains($0) }).compactMap { part in
            guard let name = text(String(part)) else { return nil }
            return attributes.first { $0.rawValue.caseInsensitiveCompare(name) == .orderedSame }
        }
    }
}
