import Foundation
import StationCore
import StationDesignKit
import SwiftUI

extension DeckCard {
    init(agent: AgentsBoard.Agent) {
        let level = DeckFormat.level(agent.level)
        let grade = agent.tier?.rawValue
        let support = agent.support
        let status = support.map { "Support \($0.label.lowercased())" } ?? "grade \(grade ?? "none")"
        let attribute = agent.attribute.flatMap { CodexArtwork.icon(for: $0, subAttribute: agent.subAttribute) }
        let specialty = agent.specialty.flatMap(CodexArtwork.icon(for:))
        self.init(
            id: "agent-\(agent.id.rawValue)", name: agent.name, art: .portrait(agent.art, agent.face),
            artID: String(agent.id.rawValue), mark: attribute,
            edge: Attribute.tint(agent.attribute, sub: agent.subAttribute),
            rarity: DeckRank(agent.rarity).map(DeckRarity.edge) ?? .none,
            tile: DeckTileText(nameLines: 1, meta: .plain("\(level) · M\(agent.mindscape)"), grade: support == nil ? grade ?? DeckFormat.ungraded : nil,
                               supportComplete: support?.complete),
            row: DeckRowText(sub: .icons([attribute, specialty], agent.specialty?.rawValue ?? ""),
                             lanes: [.figure(level), .unit("M\(agent.mindscape)"),
                                     .pips(filled: agent.build?.value.discs.count ?? 0, of: DiscSlot.allCases.count),
                                     support.map { .support(complete: $0.complete) } ?? .grade(grade)]),
            isComing: false,
            accessibilityLabel: "\(agent.name), level \(level), M\(agent.mindscape), \(status)")
    }

    init(kit agent: AgentsBoard.Agent) {
        let note = AgentsFormat.kitNote(agent)
        let attribute = agent.attribute.flatMap { CodexArtwork.icon(for: $0, subAttribute: agent.subAttribute) }
        let specialty = agent.specialty.flatMap(CodexArtwork.icon(for:))
        self.init(
            id: "kit-\(agent.id.rawValue)", name: agent.name, art: .portrait(agent.art, agent.face),
            artID: String(agent.id.rawValue), mark: attribute,
            edge: Attribute.tint(agent.attribute, sub: agent.subAttribute),
            rarity: DeckRank(agent.rarity).map(DeckRarity.edge) ?? .none,
            tile: DeckTileText(nameLines: 1, meta: .catalog(note), grade: nil),
            row: DeckRowText(sub: .icons([attribute, specialty], agent.specialty?.rawValue ?? ""),
                             lanes: [.dash, .dash, .dash, .dash]),
            isComing: false, accessibilityLabel: "\(agent.name), \(note)")
    }

    /// `opens` says when a coming agent arrives, where the page knows its region.
    init(coming: AgentsBoard.Coming, opens: String? = nil) {
        let attribute = coming.attribute.flatMap { CodexArtwork.icon(for: $0) }
        self.init(
            id: "coming-\(coming.name)", name: coming.name,
            art: coming.art == nil ? .monogram(AgentsPortrait.monogram(coming.name), label: "NO ART YET")
                : .portrait(coming.art, coming.face),
            mark: attribute, edge: Attribute.tint(coming.attribute),
            rarity: DeckRank(coming.rarity).map(DeckRarity.edge) ?? .none,
            tile: DeckTileText(nameLines: 1, meta: .catalog(opens ?? "Coming"), grade: nil),
            row: DeckRowText(sub: .icons([attribute], opens ?? "Coming"), lanes: [.dash, .dash, .dash, .dash]),
            isComing: true, accessibilityLabel: DeckFormat.sentence([coming.name, "coming", opens]))
    }

    init(bangboo: AgentsBoard.Bangboo, catalog: CatalogBangboo?) {
        let level = DeckFormat.level(bangboo.level)
        let attribute = catalog?.attribute.flatMap { CodexArtwork.icon(for: $0) }
        let faction = catalog?.faction
        self.init(
            id: "bangboo-\(bangboo.id)", name: bangboo.name, art: .bangboo(bangboo.art),
            artID: catalog?.id.map(String.init) ?? CodexKey.normalize(bangboo.name), mark: attribute,
            edge: Attribute.tint(catalog?.attribute), rarity: DeckRank(bangboo.rarity).map(DeckRarity.edge) ?? .none,
            tile: DeckTileText(nameLines: 1, meta: .plain("\(level) · R\(bangboo.rank)"), grade: nil),
            row: DeckRowText(sub: .icons([attribute] + (faction.map { [CodexArtwork.icon(forFaction: $0)] } ?? []),
                                         faction ?? catalog?.attribute?.rawValue ?? ""),
                             lanes: [.figure(level), .unit("R\(bangboo.rank)")]),
            isComing: false, accessibilityLabel: "\(bangboo.name), level \(level), R\(bangboo.rank)")
    }

    init(boss: CodexBoard.BossRow) {
        self.init(boss: boss, name: DeckFormat.bossName(boss.name))
    }

    init(boss: CodexBoard.BossRow, name: String) {
        let weakness = boss.weaknesses.first
        let stage = DeckFormat.stage(boss)
        let stars = boss.stars.map { "★ \($0)" } ?? (stage?.isTrial == true ? "★ \(DeckFormat.ungraded)" : nil)
        let tier = DeckFormat.bossTier(boss.name)
        let catalog = tier ?? weakness.map { "Weak · \($0.rawValue)" } ?? boss.tier ?? boss.faction ?? ""
        let yours = stage.flatMap { DeckFormat.joined([$0.tile, stars]) }
        let unplayed = stage?.isTrial == true && boss.stars == nil
        let weak = boss.resChips.filter { $0.percent < 0 }
        let resists = boss.resChips.filter { $0.percent >= 0 }
        let sub = DeckFormat.joined([stage?.row ?? tier ?? boss.tier, boss.level.map { "Lv \($0)" },
                                     stage == nil ? nil : stars,
                                     stage != nil && boss.showsAllResZero ? "all RES 0%" : nil])
        self.init(
            id: "boss-\(boss.id)", name: name,
            art: boss.art == nil ? .monogram(AgentsPortrait.monogram(name), label: "NO ART PUBLISHED") : .cutout(boss.art),
            artID: boss.id,
            mark: weakness.flatMap { CodexArtwork.icon(for: $0) },
            edge: weakness.map { Attribute.tint($0) } ?? PublicColor.inactiveMetal, rarity: .none,
            tile: DeckTileText(nameLines: boss.isInCurrentCycle ? 2 : 3,
                               meta: yours.map { DeckMeta(text: $0, lead: unplayed ? .hollowLamp : .lamp, isDim: false) }
                                   ?? .catalog(catalog),
                               grade: nil),
            row: DeckRowText(sub: sub.map(DeckSubLine.plain) ?? .none,
                             lanes: boss.isInCurrentCycle ? [DeckFormat.res(weak), DeckFormat.res(resists)]
                                 : [weak.isEmpty ? .dash : .icons(weak.map { CodexArtwork.icon(for: $0.attribute) }), .dash]),
            isComing: false, accessibilityLabel: DeckFormat.sentence([name, yours ?? catalog]))
    }

    init(wEngine: CodexBoard.WEngineRow) {
        let rank = DeckRank(wEngine.rarity)
        let equipped = DeckFormat.on(wEngine.equippedCount, wearer: wEngine.wearerName,
                                     detail: wEngine.refinement.map { "R\($0)" })
        let specialty = CodexArtwork.icon(for: wEngine.specialty)
        let second = DeckFormat.secondStat(wEngine)
        let atk = wEngine.baseATK.map { "\($0.upperBound)" }
        let stats = DeckFormat.joined([atk, second.map { "\($0.name) \($0.value)" }])
        self.init(
            id: "wengine-\(wEngine.id)", name: wEngine.name, art: .object(wEngine.icon),
            mark: specialty, edge: PublicColor.muted,
            rarity: rank.map(DeckRarity.wellChip) ?? .none,
            tile: DeckTileText(nameLines: 2, meta: equipped.map(DeckMeta.yours) ?? .catalog(stats ?? wEngine.specialty.rawValue),
                               grade: nil),
            row: DeckRowText(sub: equipped.map(DeckSubLine.lamp) ?? .icons([specialty], wEngine.specialty.rawValue),
                             lanes: [atk.map(DeckLaneValue.figure) ?? .dash,
                                     second.map { .stat($0.value, $0.name) } ?? .dash,
                                     rank.map(DeckLaneValue.chip) ?? .dash]),
            isComing: false,
            accessibilityLabel: DeckFormat.sentence([wEngine.name, rank.map { "rank \($0.rawValue)" }, equipped ?? stats]))
    }

    init(disc: CodexBoard.DriveDiscRow, face: URL?) {
        let equipped = DeckFormat.on(disc.equippedCount, wearer: disc.wearerName)
        let label = DeckFormat.twoPieceLabel(disc.twoPieceStat, text: disc.twoPieceText)
        let twoPiece = DeckFormat.twoPiece(label)
        self.init(
            id: "disc-\(disc.id)", name: disc.name, art: .discFace(face), mark: nil, edge: PublicColor.inactiveMetal,
            rarity: .none,
            tile: DeckTileText(nameLines: 1,
                               meta: DeckMeta(text: equipped ?? DeckFormat.notInUse, lead: equipped == nil ? .hollowLamp : .lamp,
                                              isDim: equipped == nil),
                               grade: nil, detail: "2pc \(label)", plate: .codex),
            row: DeckRowText(sub: equipped.map(DeckSubLine.lamp) ?? .hollowLamp(DeckFormat.notInUse),
                             lanes: [.stat(twoPiece.value, twoPiece.name)]),
            isComing: false,
            accessibilityLabel: DeckFormat.sentence([disc.name, "2-piece \(label)", equipped ?? DeckFormat.notInUse]))
    }

    init(codexBangboo: CodexBoard.BangbooRow) {
        let rank = DeckRank(codexBangboo.rarity)
        let attribute = codexBangboo.attribute.flatMap { CodexArtwork.icon(for: $0) }
        let faction = codexBangboo.faction
        let factionIcon = faction.flatMap(CodexArtwork.icon(forFaction:))
        let owned = codexBangboo.ownedLevel.map { "Lv \($0) · R\(codexBangboo.ownedRank ?? 0)" }
        let glyph = faction ?? codexBangboo.attribute?.rawValue
        self.init(
            id: "codex-bangboo-\(codexBangboo.id)", name: codexBangboo.name, art: .bangboo(codexBangboo.art), artID: codexBangboo.id,
            mark: attribute, edge: Attribute.tint(codexBangboo.attribute), rarity: rank.map(DeckRarity.wellChip) ?? .none,
            tile: DeckTileText(nameLines: 2, meta: owned.map(DeckMeta.yours) ?? .catalog(faction ?? "", icon: factionIcon),
                               grade: nil),
            row: DeckRowText(sub: glyph.map { .icons([faction == nil ? attribute : factionIcon], $0) } ?? .none,
                             lanes: [.yours(owned), rank.map(DeckLaneValue.chip) ?? .dash]),
            isComing: false, accessibilityLabel: DeckFormat.sentence([codexBangboo.name, owned ?? "not owned"]))
    }

    init(codexAgent: CodexBoard.AgentRow, rarity: Rarity?, portrait: URL?, face: AgentArtFace?,
         owned: AgentsBoard.Agent?) {
        var row = codexAgent
        row.rarity = rarity
        row.portrait = portrait
        row.face = face
        row.subAttribute = owned?.subAttribute
        row.owned = owned.map { CodexBoard.OwnedAgent(level: $0.level, mindscape: $0.mindscape) }
        self.init(codexAgent: row)
    }

    init(codexAgent: CodexBoard.AgentRow) {
        let rank = DeckRank(codexAgent.rarity)
        let attribute = CodexArtwork.icon(for: codexAgent.attribute, subAttribute: codexAgent.subAttribute)
        let faction = codexAgent.faction
        let factionIcon = faction.flatMap(CodexArtwork.icon(forFaction:))
        let yours = codexAgent.owned.map { "Lv \(DeckFormat.level($0.level)) · M\($0.mindscape)" }
        self.init(
            id: "codex-agent-\(codexAgent.id.rawValue)", name: codexAgent.name,
            art: .portrait(codexAgent.portrait, codexAgent.face), artID: String(codexAgent.id.rawValue),
            mark: attribute, edge: Attribute.tint(codexAgent.attribute, sub: codexAgent.subAttribute),
            rarity: rank.map(DeckRarity.edge) ?? .none,
            tile: DeckTileText(nameLines: 1, meta: yours.map(DeckMeta.yours) ?? .catalog(faction ?? "", icon: factionIcon),
                               grade: nil, plate: .compact),
            row: DeckRowText(sub: .icons([attribute] + (factionIcon == nil ? [] : [factionIcon]),
                                         faction ?? codexAgent.attribute.rawValue),
                             lanes: [.yours(yours), rank.map(DeckLaneValue.chip) ?? .dash]),
            isComing: false, accessibilityLabel: DeckFormat.sentence([codexAgent.name, yours ?? "not owned"]))
    }

    init(codexComing coming: CodexBoard.ComingRow) {
        let rank = DeckRank(coming.rarity)
        let attribute = coming.attribute.flatMap { CodexArtwork.icon(for: $0) }
        let factionIcon = coming.faction.flatMap(CodexArtwork.icon(forFaction:))
        self.init(
            id: "codex-coming-\(coming.name)", name: coming.name,
            art: coming.portrait == nil ? .monogram(AgentsPortrait.monogram(coming.name), label: "NO ART YET")
                : .portrait(coming.portrait, coming.face),
            artID: coming.agentID.map { String($0.rawValue) },
            mark: attribute, edge: Attribute.tint(coming.attribute), rarity: rank.map(DeckRarity.edge) ?? .none,
            tile: DeckTileText(nameLines: 1, meta: .catalog(DeckFormat.coming), grade: nil, plate: .compact),
            row: DeckRowText(sub: .icons([attribute] + (factionIcon == nil ? [] : [factionIcon]),
                                         coming.faction ?? coming.attribute?.rawValue ?? ""),
                             lanes: [.word(DeckFormat.coming), rank.map(DeckLaneValue.chip) ?? .dash]),
            isComing: true, accessibilityLabel: DeckFormat.sentence([coming.name, "coming"]))
    }
}

enum DeckFormat {
    static let ungraded = "–"
    static let notInUse = "Not in use"
    static let coming = "Coming"
    static let trialCount = 3

    struct Stage {
        let tile: String
        let row: String
        let isTrial: Bool
    }

    static func stage(_ boss: CodexBoard.BossRow) -> Stage? {
        guard boss.isInCurrentCycle else { return nil }
        if boss.isAdversity { return Stage(tile: "Adversity", row: "Adversity", isTrial: false) }
        guard let number = boss.stageNumber else { return Stage(tile: "This cycle", row: "This cycle", isTrial: false) }
        if number > trialCount { return Stage(tile: "Bonus", row: "Bonus", isTrial: false) }
        return Stage(tile: "Stage \(number)", row: "Trial \(number)", isTrial: true)
    }

    static func level(_ level: Int) -> String { level > 0 ? "\(level)" : "–" }

    static func bossTier(_ name: String) -> String? {
        guard !name.contains("???"), let dash = name.range(of: " - ", options: .backwards) else { return nil }
        let tier = name[..<dash.lowerBound].trimmingCharacters(in: .whitespaces)
        return tier.isEmpty ? nil : tier
    }

    static func bangbooTitle(_ name: String, softBreak: Bool = false) -> String {
        guard name.count > 10, name.hasSuffix("boo"), !name.contains(where: \.isWhitespace) else { return name }
        return String(name.dropLast(3)) + (softBreak ? "\u{200B}boo" : "\nboo")
    }

    static func bossName(_ name: String) -> String {
        guard !name.contains("???"), let dash = name.range(of: " - ", options: .backwards) else { return name }
        let short = name[dash.upperBound...].trimmingCharacters(in: .whitespaces)
        return short.isEmpty ? name : short
    }

    /// Every boss in a list by the name its card shows. When dropping the family leaves two bosses with one name, the
    /// boss that dropped it takes the catalog's short name, or keeps its family if that name is taken too.
    static func bossNames(_ rows: [CodexBoard.BossRow]) -> [CodexBoard.BossRow.ID: String] {
        let bare = rows.map { bossName($0.name) }
        var bareCounts: [String: Int] = [:]
        bareCounts.reserveCapacity(bare.count)
        for name in bare { bareCounts[name, default: 0] += 1 }
        var shortCounts: [String: Int] = [:]
        shortCounts.reserveCapacity(rows.count)
        for row in rows { shortCounts[row.shortName, default: 0] += 1 }
        var shown: [CodexBoard.BossRow.ID: String] = [:]
        shown.reserveCapacity(rows.count)
        for (row, name) in zip(rows, bare) {
            if shown[row.id] != nil { continue }
            guard name != row.name, (bareCounts[name] ?? 0) > 1 else {
                shown[row.id] = name
                continue
            }
            let isFree = bareCounts[row.shortName] == nil && shortCounts[row.shortName] == 1
            shown[row.id] = isFree ? row.shortName : row.name
        }
        return shown
    }

    static func on(_ count: Int, wearer: String?, detail: String? = nil) -> String? {
        guard count > 0 else { return nil }
        guard let wearer else { return count == 1 ? "On 1 agent" : "On \(count) agents" }
        return joined(["On \(wearer)", detail])
    }

    static func secondStat(_ engine: CodexBoard.WEngineRow) -> (value: String, name: String)? {
        if let stat = engine.secondaryStat { return (self.stat(stat), shortStat(stat.name)) }
        guard let amount = engine.tableSecondary else { return nil }
        let figure = whole(amount.value)
        return (amount.stat.isPercent ? "\(figure)%" : figure, shortStat(BuildFormat.mainName(amount.stat)))
    }

    /// The boards' short forms: "En. Regen" (05.4), "Anomaly Prof." and "Anomaly Mast." (04.9).
    static func shortStat(_ name: String) -> String {
        switch name {
        case "Energy Regen": "En. Regen"
        case "Anomaly Proficiency": "Anomaly Prof."
        case "Anomaly Mastery": "Anomaly Mast."
        default: name
        }
    }

    private static let twoPieceTrimSet = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "."))
    private static let increasesPrefixRegex = /^Increases (.+?) by (\d+(?:\.\d+)?%?)$/
    private static let increasesSuffixRegex = /^(.+?) (?:increases|is increased) by (\d+(?:\.\d+)?%?)$/

    static func twoPieceLabel(_ stat: StatAmount?, text: String) -> String {
        if let stat { return BuildFormat.bonus(stat) }
        let text = text.trimmingCharacters(in: twoPieceTrimSet)
        let increase = text.firstMatch(of: increasesPrefixRegex)
            .map { (String($0.1), String($0.2)) }
            ?? text.firstMatch(of: increasesSuffixRegex).map { (String($0.1), String($0.2)) }
        guard let (subject, value) = increase else { return text }
        let named = subject.replacingOccurrences(of: " of attacks", with: "")
            .replacingOccurrences(of: "Basic Attack", with: "Basic ATK")
        return "\(named) +\(value)"
    }

    static func whole(_ value: Double) -> String {
        value.rounded() == value ? "\(Int(value))" : value.formatted(.number.precision(.fractionLength(1)))
    }

    static func stat(_ stat: WEngineCodexEntry.SecondaryStat) -> String {
        let figure = whole(stat.values.upperBound)
        return stat.isPercent ? "\(figure)%" : figure
    }

    static func twoPiece(_ text: String) -> (value: String, name: String) {
        // Equivalent to /^(.*?)\s*([+−-]\s?\d+(?:\.\d+)?%?)$/ without runtime Regex compilation.
        let scalars = text.unicodeScalars
        var idx = scalars.endIndex
        if idx > scalars.startIndex {
            let prev = scalars.index(before: idx)
            if scalars[prev] == "%" { idx = prev }
        }
        let afterDigits = idx
        while idx > scalars.startIndex {
            let prev = scalars.index(before: idx)
            let v = scalars[prev].value
            if v >= 0x30 && v <= 0x39 { idx = prev } else { break }
        }
        guard idx < afterDigits else { return ("", text) }
        if idx > scalars.startIndex {
            let dotIdx = scalars.index(before: idx)
            if scalars[dotIdx] == ".", dotIdx > scalars.startIndex {
                let beforeDot = scalars.index(before: dotIdx)
                let bv = scalars[beforeDot].value
                if bv >= 0x30 && bv <= 0x39 {
                    idx = beforeDot
                    while idx > scalars.startIndex {
                        let prev = scalars.index(before: idx)
                        let v = scalars[prev].value
                        if v >= 0x30 && v <= 0x39 { idx = prev } else { break }
                    }
                }
            }
        }
        let digitsStart = idx
        var hasInnerSpace = false
        if idx > scalars.startIndex {
            let prev = scalars.index(before: idx)
            if scalars[prev].properties.isWhitespace {
                hasInnerSpace = scalars[prev] == " "
                idx = prev
            }
        }
        guard idx > scalars.startIndex else { return ("", text) }
        let signIdx = scalars.index(before: idx)
        let signVal = scalars[signIdx].value
        guard signVal == 0x2B || signVal == 0x2212 || signVal == 0x2D else { return ("", text) } // + − -
        var nameEnd = signIdx
        while nameEnd > scalars.startIndex {
            let prev = scalars.index(before: nameEnd)
            if scalars[prev].properties.isWhitespace { nameEnd = prev } else { break }
        }
        let rawValue = text[signIdx...]
        let value = hasInnerSpace ? String(text[signIdx]) + String(text[digitsStart...]) : String(rawValue)
        return (value, String(text[..<nameEnd]))
    }

    static func res(_ chips: [CodexBoard.ResChip]) -> DeckLaneValue {
        guard !chips.isEmpty else { return .dash }
        return .res(chips.map { chip in
            DeckRes(icon: CodexArtwork.icon(for: chip.attribute),
                    value: chip.percent < 0 ? "\u{2212}\(-chip.percent)" : "+\(chip.percent)", isWeak: chip.percent < 0)
        })
    }

    static func joined(_ parts: [String?]) -> String? {
        let parts = parts.compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func sentence(_ parts: [String?]) -> String {
        parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
