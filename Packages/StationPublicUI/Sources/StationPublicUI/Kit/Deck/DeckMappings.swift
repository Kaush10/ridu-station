import Foundation
import StationCore
import StationDesignKit
import SwiftUI

extension DeckCard {
    init(agent: AgentsBoard.Agent) {
        let level = DeckFormat.level(agent.level)
        let grade = agent.tier?.rawValue
        let attribute = agent.attribute.flatMap { CodexArtwork.icon(for: $0, subAttribute: agent.subAttribute) }
        let specialty = agent.specialty.flatMap(CodexArtwork.icon(for:))
        self.init(
            id: "agent-\(agent.id.rawValue)", name: agent.name, art: .portrait(agent.art, agent.face), mark: attribute,
            edge: Attribute.tint(agent.attribute, sub: agent.subAttribute),
            rarity: DeckRank(agent.rarity).map(DeckRarity.edge) ?? .none,
            tile: DeckTileText(nameLines: 1, meta: .plain("\(level) · M\(agent.mindscape)"), grade: grade ?? DeckFormat.ungraded),
            row: DeckRowText(sub: .icons([attribute, specialty], agent.specialty?.rawValue ?? ""),
                             lanes: [.figure(level), .unit("M\(agent.mindscape)"),
                                     .pips(filled: agent.build?.value.discs.count ?? 0, of: DiscSlot.allCases.count),
                                     .grade(grade)]),
            isComing: false,
            accessibilityLabel: "\(agent.name), level \(level), M\(agent.mindscape), grade \(grade ?? "none")")
    }

    init(kit agent: AgentsBoard.Agent) {
        let note = AgentsFormat.kitNote(agent)
        let attribute = agent.attribute.flatMap { CodexArtwork.icon(for: $0, subAttribute: agent.subAttribute) }
        let specialty = agent.specialty.flatMap(CodexArtwork.icon(for:))
        self.init(
            id: "kit-\(agent.id.rawValue)", name: agent.name, art: .portrait(agent.art, agent.face), mark: attribute,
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
            id: "bangboo-\(bangboo.id)", name: bangboo.name, art: .contained(bangboo.art), mark: attribute,
            edge: Attribute.tint(catalog?.attribute), rarity: DeckRank(bangboo.rarity).map(DeckRarity.edge) ?? .none,
            tile: DeckTileText(nameLines: 1, meta: .plain("\(level) · R\(bangboo.rank)"), grade: nil),
            row: DeckRowText(sub: .icons([attribute] + (faction.map { [CodexArtwork.icon(forFaction: $0)] } ?? []),
                                         faction ?? catalog?.attribute?.rawValue ?? ""),
                             lanes: [.figure(level), .unit("R\(bangboo.rank)")]),
            isComing: false, accessibilityLabel: "\(bangboo.name), level \(level), R\(bangboo.rank)")
    }

    /// A trial's stars read "★ –" on an unlit lamp until this cycle has a run of it.
    init(boss: CodexBoard.BossRow) {
        let name = DeckFormat.bossName(boss.name)
        let weakness = boss.weaknesses.first
        let stage = DeckFormat.stage(boss)
        let stars = boss.stars.map { "★ \($0)" } ?? (stage?.isTrial == true ? "★ \(DeckFormat.ungraded)" : nil)
        let tier = DeckFormat.bossTier(boss.name)
        let catalog = tier ?? weakness.map { "Weak · \($0.rawValue)" } ?? boss.tier ?? boss.faction ?? ""
        let yours = stage.flatMap { DeckFormat.joined([$0.tile, stars]) }
        let unplayed = stage?.isTrial == true && boss.stars == nil
        let weak = boss.resChips.filter { $0.percent < 0 }
        let resists = boss.resChips.filter { $0.percent >= 0 }
        // 05.2: a catalog row reads its tier ("Discordant Solo"); its weaknesses are in the WEAK lane.
        let sub = DeckFormat.joined([stage?.row ?? tier ?? boss.tier, boss.level.map { "Lv \($0)" },
                                     stage == nil ? nil : stars,
                                     stage != nil && boss.showsAllResZero ? "all RES 0%" : nil])
        self.init(
            id: "boss-\(boss.id)", name: name,
            art: boss.art == nil ? .monogram(AgentsPortrait.monogram(name), label: "NO ART PUBLISHED") : .cutout(boss.art),
            mark: weakness.flatMap { CodexArtwork.icon(for: $0) },
            edge: weakness.map { Attribute.tint($0) } ?? PublicColor.inactiveMetal, rarity: .none,
            // 05.1: a rail card reserves two lines for the name, a catalog card three.
            tile: DeckTileText(nameLines: boss.isInCurrentCycle ? 2 : 3,
                               meta: yours.map { DeckMeta(text: $0, lead: unplayed ? .hollowLamp : .lamp, isDim: false) }
                                   ?? .catalog(catalog),
                               grade: nil),
            row: DeckRowText(sub: sub.map(DeckSubLine.plain) ?? .none,
                             // 05.2: a catalog boss's percentages aren't known, so its weaknesses are icons alone.
                             lanes: boss.isInCurrentCycle ? [DeckFormat.res(weak), DeckFormat.res(resists)]
                                 : [weak.isEmpty ? .dash : .icons(weak.map { CodexArtwork.icon(for: $0.attribute) }), .dash]),
            isComing: false, accessibilityLabel: DeckFormat.sentence([name, yours ?? catalog]))
    }

    /// A catalog engine reads its Lv 60 base ATK and second stat ("713 · HP 30%"); one on your agents, who wears it.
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

    /// The lamp says who wears the set, or "Not in use" unlit; the 2-piece bonus reads short ("ATK +10%").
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
            id: "codex-bangboo-\(codexBangboo.id)", name: codexBangboo.name, art: .contained(codexBangboo.art),
            mark: attribute, edge: Attribute.tint(codexBangboo.attribute), rarity: rank.map(DeckRarity.chip) ?? .none,
            tile: DeckTileText(nameLines: 2, meta: owned.map(DeckMeta.yours) ?? .catalog(faction ?? "", icon: factionIcon),
                               grade: nil),
            row: DeckRowText(sub: glyph.map { .icons([faction == nil ? attribute : factionIcon], $0) } ?? .none,
                             // 05.8 draws "Lv 60 · R3" in the YOURS lane (its caption says "Lv 60"; the board wins).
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
            art: .portrait(codexAgent.portrait, codexAgent.face),
            mark: attribute, edge: Attribute.tint(codexAgent.attribute, sub: codexAgent.subAttribute),
            rarity: rank.map(DeckRarity.chip) ?? .none,
            tile: DeckTileText(nameLines: 1, meta: yours.map(DeckMeta.yours) ?? .catalog(faction ?? "", icon: factionIcon),
                               grade: nil, plate: .compact),
            row: DeckRowText(sub: .icons([attribute] + (factionIcon == nil ? [] : [factionIcon]),
                                         faction ?? codexAgent.attribute.rawValue),
                             lanes: [.yours(yours), rank.map(DeckLaneValue.chip) ?? .dash]),
            isComing: false, accessibilityLabel: DeckFormat.sentence([codexAgent.name, yours ?? "not owned"]))
    }

    /// A coming agent in the Codex: the YOURS lane reads "Coming", and an agent without a render shows its initials.
    init(codexComing coming: CodexBoard.ComingRow) {
        let rank = DeckRank(coming.rarity)
        let attribute = coming.attribute.flatMap { CodexArtwork.icon(for: $0) }
        let factionIcon = coming.faction.flatMap(CodexArtwork.icon(forFaction:))
        self.init(
            id: "codex-coming-\(coming.name)", name: coming.name,
            art: coming.portrait == nil ? .monogram(AgentsPortrait.monogram(coming.name), label: "NO ART YET")
                : .portrait(coming.portrait, coming.face),
            mark: attribute, edge: Attribute.tint(coming.attribute), rarity: rank.map(DeckRarity.chip) ?? .none,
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
    /// A cycle's scored trials; a trial after them is the bonus stage.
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

    /// A catalog name's family, "Discordant Solo" in "Discordant Solo - Vesper"; nil for a plain or masked name.
    static func bossTier(_ name: String) -> String? {
        guard !name.contains("???"), let dash = name.range(of: " - ", options: .backwards) else { return nil }
        let tier = name[..<dash.lowerBound].trimmingCharacters(in: .whitespaces)
        return tier.isEmpty ? nil : tier
    }

    static func bossName(_ name: String) -> String {
        guard !name.contains("???"), let dash = name.range(of: " - ", options: .backwards) else { return name }
        let short = name[dash.upperBound...].trimmingCharacters(in: .whitespaces)
        return short.isEmpty ? name : short
    }

    static func on(_ count: Int, wearer: String?, detail: String? = nil) -> String? {
        guard count > 0 else { return nil }
        guard let wearer else { return count == 1 ? "On 1 agent" : "On \(count) agents" }
        return joined(["On \(wearer)", detail])
    }

    /// The engine's Lv 60 second stat, from the wiki when it has one, else from the Enka tables.
    static func secondStat(_ engine: CodexBoard.WEngineRow) -> (value: String, name: String)? {
        if let stat = engine.secondaryStat { return (self.stat(stat), shortStat(stat.name)) }
        guard let amount = engine.tableSecondary else { return nil }
        let figure = whole(amount.value)
        return (amount.stat.isPercent ? "\(figure)%" : figure, shortStat(BuildFormat.mainName(amount.stat)))
    }

    /// Long stat names shortened to fit the 60 pt lane.
    static func shortStat(_ name: String) -> String {
        name == "Energy Regen" ? "En. Regen" : name
    }

    /// The 2-piece bonus as a stat and a signed value: "ATK +10%", "Daze +6%", "Basic ATK DMG +15%".
    static func twoPieceLabel(_ stat: StatAmount?, text: String) -> String {
        if let stat { return BuildFormat.bonus(stat) }
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        let increase = text.firstMatch(of: /^Increases (.+?) by (\d+(?:\.\d+)?%?)$/)
            .map { (String($0.1), String($0.2)) }
            ?? text.firstMatch(of: /^(.+?) (?:increases|is increased) by (\d+(?:\.\d+)?%?)$/).map { (String($0.1), String($0.2)) }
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
        guard let match = text.firstMatch(of: /^(.*?)\s*([+−-]\s?\d+(?:\.\d+)?%?)$/) else { return ("", text) }
        return (String(match.2).replacingOccurrences(of: " ", with: ""), String(match.1))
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
