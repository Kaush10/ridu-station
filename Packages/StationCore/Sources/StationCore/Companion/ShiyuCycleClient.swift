import Foundation

public struct ShiyuHalfBrief: Hashable, Codable, Sendable {
    public let enemyNames: [String]
    public let enemyLevel: Int?
    public let recommendedAttributes: [Attribute]
    public let weaknesses: [Attribute]
    public let resistances: [Attribute]
}

public struct ShiyuFrontierStage: Hashable, Codable, Sendable {
    public struct Room: Hashable, Codable, Sendable {
        public let number: Int
        public let encounter: ShiyuHalfBrief
        public let targetSRankCondition: StructuredMechanic?
    }

    public let number: Int
    public internal(set) var firstHalf: ShiyuHalfBrief?
    public internal(set) var secondHalf: ShiyuHalfBrief?
    public internal(set) var rooms: [Room] = []
    public internal(set) var targetSRankCondition: StructuredMechanic?

    public var targetSRankTimeSeconds: Int? {
        guard let target = targetSRankCondition?.text.firstMatch(of: /(?i)\b([0-9]+)\s*(s|seconds?|minutes?)\b/),
              let count = Int(target.1) else { return nil }
        if target.2.lowercased().hasPrefix("min") {
            let (seconds, overflow) = count.multipliedReportingOverflow(by: 60)
            return overflow ? nil : seconds
        }
        return count
    }
}

public struct ShiyuCycleBrief: Hashable, Codable, Sendable {
    public let cycleId: String
    public let startsAt: Date
    public let endsAt: Date
    public let buff: StructuredMechanic?
    public let stages: [ShiyuFrontierStage]
    public let savedAt: Date?
}

public struct ShiyuCycleClient: Sendable {
    private static let titlePrefix = "Shiyu Defense/Critical Node/"
    private let wiki: MediaWikiClient
    private let rotations: CompanionCache<[String]>
    private let cycles: CompanionCache<Cycle>
    private let now: @Sendable () -> Date

    public init(session: URLSession = .shared, apiURL: URL? = nil,
                cacheDirectory: URL = .cachesDirectory.appending(path: "StationCore", directoryHint: .isDirectory),
                now: @escaping @Sendable () -> Date = { Date() }) {
        wiki = MediaWikiClient(session: session, apiURL: apiURL ?? MediaWikiClient.apiURL)
        rotations = CompanionCache(directory: cacheDirectory, namespace: "shiyu-rotations", freshFor: 3_600, now: now)
        cycles = CompanionCache(directory: cacheDirectory, namespace: "shiyu-cycles", freshFor: 86_400, now: now)
        self.now = now
    }

    public func cycle(id: String, on region: ServerRegion = .asia) async throws -> ShiyuCycleBrief {
        guard EncounterWikiMarkup.cycleDay(id) != nil else { throw EncounterWikiError.invalidCycleID(id) }
        let cached = try await cycles.entry(for: "\(wiki.apiURL.absoluteString)|\(id)", staleWhileRevalidate: true) {
            try await loadCycle(id: id)
        }
        try Task.checkCancellation()
        let interval = cached.value.window.interval(on: region)
        return ShiyuCycleBrief(cycleId: id, startsAt: interval.start, endsAt: interval.end,
                               buff: cached.value.buff, stages: cached.value.stages, savedAt: cached.fetchedAt)
    }

    public func currentCycle(on region: ServerRegion = .asia, at instant: Date? = nil) async throws -> ShiyuCycleBrief? {
        let instant = instant ?? now()
        for id in try await rotationIDs(limit: 20) {
            try Task.checkCancellation()
            if let day = EncounterWikiMarkup.cycleDay(id),
               EncounterWikiMarkup.earliestCycleStartEpoch(for: day) > instant.timeIntervalSince1970 { continue }
            guard let brief = try await availableCycle(id: id, on: region), brief.startsAt <= instant else { continue }
            return instant < brief.endsAt ? brief : nil
        }
        return nil
    }

    public func recentCycles(limit: Int = 6, on region: ServerRegion = .asia) async throws -> [ShiyuCycleBrief] {
        guard limit > 0 else { return [] }
        var briefs: [ShiyuCycleBrief] = []
        for id in try await rotationIDs(limit: max(20, min(limit, 499) + 1)) {
            try Task.checkCancellation()
            if let brief = try await availableCycle(id: id, on: region) { briefs.append(brief) }
            if briefs.count == limit { break }
        }
        return briefs
    }

    private func availableCycle(id: String, on region: ServerRegion) async throws -> ShiyuCycleBrief? {
        do {
            return try await cycle(id: id, on: region)
        } catch EncounterWikiError.missingArticle(_), EncounterWikiError.malformedArticle(_) {
            return nil
        }
    }

    private func rotationIDs(limit: Int) async throws -> [String] {
        try await rotations.value(for: "\(wiki.apiURL.absoluteString)|\(limit)", staleWhileRevalidate: true) {
            let titles = try await wiki.categoryMembers("Shiyu Defense", limit: limit, newestFirst: true)
            let ids = titles.compactMap { title -> String? in
                guard title.hasPrefix(Self.titlePrefix) else { return nil }
                let id = String(title.dropFirst(Self.titlePrefix.count))
                return EncounterWikiMarkup.cycleDay(id) == nil ? nil : id
            }
            guard !ids.isEmpty else { throw EncounterWikiError.malformedArticle("Category:Shiyu Defense") }
            return Set(ids).sorted(by: >)
        }
    }

    private func loadCycle(id: String) async throws -> Cycle {
        let title = Self.titlePrefix + id
        guard let article = try await wiki.article(title) else { throw EncounterWikiError.missingArticle(title) }
        let sections = EncounterWikiMarkup.sections(in: article.markup)
        let stages = Self.frontiers(in: sections)
        guard let infobox = WikiTemplateParser.templates(in: article.markup, named: "Event Infobox").first,
              let window = EncounterWikiMarkup.window(in: infobox), !stages.isEmpty
        else { throw EncounterWikiError.malformedArticle(article.title) }

        let buff = sections.lazy.filter { ["frontier info", "buffs", "cycle buff"].contains($0.heading.lowercased()) }
            .compactMap { Self.mechanic($0.body) }.first
        let scouted = try await addingAffinities(to: stages)
        try Task.checkCancellation()
        return Cycle(window: window, buff: buff, stages: scouted)
    }

    private func addingAffinities(to stages: [ShiyuFrontierStage]) async throws -> [ShiyuFrontierStage] {
        try Task.checkCancellation()
        let names = Set(stages.flatMap { stage in
            ([stage.firstHalf, stage.secondHalf].compactMap { $0 } + stage.rooms.map(\.encounter)).filter {
                $0.weaknesses.isEmpty || $0.resistances.isEmpty
            }.flatMap(\.enemyNames)
        }).sorted()
        guard !names.isEmpty else { return stages }
        let articles: [String: WikiArticle]
        do {
            articles = try await wiki.articles(names)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            try Task.checkCancellation()
            return stages
        }
        let enemies = articles.compactMapValues {
            WikiTemplateParser.templates(in: $0.markup, named: "Enemy Infobox").first
        }
        return stages.map { stage in
            var stage = stage
            stage.firstHalf = stage.firstHalf.map { Self.addAffinities(to: $0, from: enemies) }
            stage.secondHalf = stage.secondHalf.map { Self.addAffinities(to: $0, from: enemies) }
            stage.rooms = stage.rooms.map { room in
                .init(number: room.number, encounter: Self.addAffinities(to: room.encounter, from: enemies),
                      targetSRankCondition: room.targetSRankCondition)
            }
            return stage
        }
    }

    private static func addAffinities(to half: ShiyuHalfBrief, from enemies: [String: WikiTemplateParser.Template]) -> ShiyuHalfBrief {
        let boxes = half.enemyNames.compactMap { enemies[$0] }
        guard boxes.count == half.enemyNames.count, !boxes.isEmpty else { return half }
        let weaknesses = half.weaknesses.isEmpty ? commonAttributes("weakness", in: boxes) : half.weaknesses
        let resistances = half.resistances.isEmpty ? commonAttributes("resistance", in: boxes) : half.resistances
        return ShiyuHalfBrief(enemyNames: half.enemyNames, enemyLevel: half.enemyLevel,
                              recommendedAttributes: half.recommendedAttributes, weaknesses: weaknesses,
                              resistances: resistances)
    }

    private static func commonAttributes(_ field: String, in boxes: [WikiTemplateParser.Template]) -> [Attribute] {
        let sets = boxes.map { EncounterWikiMarkup.attributes($0[field]) }
        return sets.first?.filter { attribute in sets.dropFirst().allSatisfy { $0.contains(attribute) } } ?? []
    }

    private static func frontiers(in sections: [EncounterWikiMarkup.Section]) -> [ShiyuFrontierStage] {
        var stages: [Int: ShiyuFrontierStage] = [:]
        var current: Int?
        var groupTarget: StructuredMechanic?
        for section in sections {
            if section.level == 2 {
                current = nil
                groupTarget = nil
            }
            if let number = frontierNumber(section.heading) {
                current = number
                if stages[number] == nil {
                    stages[number] = ShiyuFrontierStage(number: number, targetSRankCondition: groupTarget)
                }
            }
            if section.heading.caseInsensitiveCompare("Objectives") == .orderedSame,
               let target = sRankObjective(in: section.body) {
                if let current {
                    stages[current]?.targetSRankCondition = target
                } else {
                    groupTarget = target
                }
            }

            guard let number = current else { continue }
            if let table = WikiTemplateParser.templates(in: section.body, named: "Shiyu Defense Stage").first {
                stages[number]?.firstHalf = half(1, in: table)
                stages[number]?.secondHalf = half(2, in: table)
                if let target = mechanic(table["tarS"]) { stages[number]?.targetSRankCondition = target }
            }
            for table in WikiTemplateParser.templates(in: section.body, named: "Challenge Stage Table") {
                guard let room = room(in: table, heading: section.heading),
                      stages[number]?.rooms.contains(where: { $0.number == room.number }) == false else { continue }
                stages[number]?.rooms.append(room)
            }
        }
        return stages.values
            .filter { $0.firstHalf != nil || $0.secondHalf != nil || !$0.rooms.isEmpty }
            .map { stage in
                var stage = stage
                stage.rooms.sort { $0.number < $1.number }
                return stage
            }
            .sorted { $0.number < $1.number }
    }

    private static func frontierNumber(_ heading: String) -> Int? {
        let normalized = heading.lowercased()
        let ordinals = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh"]
        if let ordinal = ordinals.firstIndex(where: { normalized == "\($0) frontier" }) { return ordinal + 1 }
        let number = normalized.wholeMatch(of: /frontier\s*([0-9]+)/)?.1
            ?? normalized.wholeMatch(of: /([0-9]+)(?:st|nd|rd|th)?\s+frontier/)?.1
        return number.flatMap(positiveInt)
    }

    private static func half(_ number: Int, in table: WikiTemplateParser.Template) -> ShiyuHalfBrief? {
        let waves = waveEnemies(in: table, prefix: "t\(number)w")
        let level = positiveInt(table["enemylv"])
        let recommended = EncounterWikiMarkup.attributes(table["ratt\(number)"])
        let weaknesses = EncounterWikiMarkup.attributes(table["weakness\(number)"])
        let resistances = EncounterWikiMarkup.attributes(table["resistance\(number)"])
        guard !waves.isEmpty || !recommended.isEmpty || !weaknesses.isEmpty || !resistances.isEmpty else { return nil }
        return ShiyuHalfBrief(enemyNames: waves, enemyLevel: level, recommendedAttributes: recommended,
                              weaknesses: weaknesses, resistances: resistances)
    }

    private static func room(in table: WikiTemplateParser.Template, heading: String) -> ShiyuFrontierStage.Room? {
        let label = EncounterWikiMarkup.text(table["node"]) ?? heading
        guard let match = label.wholeMatch(of: /(?i)Room\s+([0-9]+)/), let number = positiveInt(match.1) else { return nil }
        let enemies = waveEnemies(in: table, prefix: "w")
        guard !enemies.isEmpty else { return nil }
        let encounter = ShiyuHalfBrief(enemyNames: enemies, enemyLevel: positiveInt(table["eLev"]),
                                       recommendedAttributes: [], weaknesses: EncounterWikiMarkup.attributes(table["eWeak"]),
                                       resistances: EncounterWikiMarkup.attributes(table["eRes"]))
        return .init(number: number, encounter: encounter, targetSRankCondition: mechanic(table["tarS"]))
    }

    private static func waveEnemies(in table: WikiTemplateParser.Template, prefix: String) -> [String] {
        let waves = table.parameters.compactMap { key, markup -> (number: Int, names: String)? in
            guard key.hasPrefix(prefix), let number = positiveInt(key.dropFirst(prefix.count)),
                  let names = EncounterWikiMarkup.text(markup) else { return nil }
            return (number, names)
        }.sorted { $0.number < $1.number }
        let separator = table["delim"].flatMap { $0.isEmpty ? nil : $0 } ?? ","
        var seen: Set<String> = []
        return waves.flatMap { wave in
            wave.names.components(separatedBy: separator).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        }.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    private static func positiveInt(_ text: (some StringProtocol)?) -> Int? {
        guard let text, let value = Int(text), value > 0 else { return nil }
        return value
    }

    private static func sRankObjective(in markup: String) -> StructuredMechanic? {
        let withoutComments = markup.replacingOccurrences(of: #"(?s)<!--.*?(?:-->|$)"#, with: "", options: .regularExpression)
        for line in withoutComments.split(whereSeparator: \.isNewline) {
            guard let iconEnd = objectiveSRankIconEnd(in: line) else { continue }
            let target = line[iconEnd...].drop(while: { $0.isWhitespace || "-:".contains($0) })
            if let description = mechanic(String(target)) { return description }
        }
        return nil
    }

    private static func objectiveSRankIconEnd(in line: Substring) -> Substring.Index? {
        var index = line.startIndex
        while index < line.endIndex {
            guard line[index...].hasPrefix("{{") else {
                index = line.index(after: index)
                continue
            }
            if line[index...].hasPrefix("{{{") {
                index = line.index(index, offsetBy: 3)
                continue
            }
            let bodyStart = line.index(index, offsetBy: 2)
            guard let end = templateClosingEnd(in: line, from: bodyStart) else {
                index = bodyStart
                continue
            }
            let nameEnd = line[bodyStart..<end].firstIndex(where: { $0 == "|" || $0 == "}" }) ?? end
            let templateName = line[bodyStart..<nameEnd]
                .replacingOccurrences(of: "_", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            if templateName == "icon",
               let icon = WikiTemplateParser.templates(in: String(line[index..<end]), named: "Icon").first,
               icon[1]?.caseInsensitiveCompare("Objective Rank S") == .orderedSame {
                return end
            }
            index = bodyStart
        }
        return nil
    }

    private static func templateClosingEnd(in line: Substring, from bodyStart: Substring.Index) -> Substring.Index? {
        var stack: [Int] = [2]
        var cursor = bodyStart
        while cursor < line.endIndex, let expected = stack.last {
            if expected == 3, line[cursor...].hasPrefix("}}}") {
                stack.removeLast()
                cursor = line.index(cursor, offsetBy: 3)
            } else if expected == 2, line[cursor...].hasPrefix("}}") {
                stack.removeLast()
                cursor = line.index(cursor, offsetBy: 2)
            } else if line[cursor...].hasPrefix("{{{") {
                stack.append(3)
                cursor = line.index(cursor, offsetBy: 3)
            } else if line[cursor...].hasPrefix("{{") {
                stack.append(2)
                cursor = line.index(cursor, offsetBy: 2)
            } else {
                cursor = line.index(after: cursor)
            }
        }
        return stack.isEmpty ? cursor : nil
    }

    private static func mechanic(_ markup: String?) -> StructuredMechanic? {
        guard let markup else { return nil }
        let mechanic = WikiTemplateParser.structured(markup)
        return mechanic.text.isEmpty ? nil : mechanic
    }

    private struct Cycle: Codable, Sendable {
        let window: EventWindow
        let buff: StructuredMechanic?
        let stages: [ShiyuFrontierStage]
    }
}
