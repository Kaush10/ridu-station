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

    /// A released agent with no account behind it: the kit opens, there is nothing to grade.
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

    init(boss: CodexBoard.BossRow) {
        let name = DeckFormat.bossName(boss.name)
        let weakness = boss.weaknesses.first
        let stage: (tile: String, row: String)? = switch (boss.isInCurrentCycle, boss.isAdversity, boss.stageNumber) {
        case (true, true, _): ("Adversity", "Adversity")
        case let (true, false, number?): ("Stage \(number)", "Trial \(number)")
        case (true, false, nil): ("This cycle", "This cycle")
        case (false, _, _): nil
        }
        let catalog = weakness.map { "Weak · \($0.rawValue)" } ?? boss.tier ?? boss.faction ?? ""
        let yours = stage.flatMap { DeckFormat.joined([$0.tile, boss.stars.map { "★ \($0)" }]) }
        let weak = boss.resChips.filter { $0.percent < 0 }
        let resists = boss.resChips.filter { $0.percent >= 0 }
        self.init(
            id: "boss-\(boss.id)", name: name,
            art: boss.art == nil ? .monogram(AgentsPortrait.monogram(name), label: "NO ART PUBLISHED") : .cutout(boss.art),
            mark: weakness.flatMap { CodexArtwork.icon(for: $0) },
            edge: weakness.map { Attribute.tint($0) } ?? PublicColor.faint, rarity: .none,
            tile: DeckTileText(nameLines: 3, meta: yours.map(DeckMeta.yours) ?? .catalog(catalog), grade: nil),
            row: DeckRowText(sub: DeckFormat.joined([stage?.row ?? boss.tier, boss.level.map { "Lv \($0)" }])
                                 .map(DeckSubLine.plain) ?? .none,
                             lanes: [DeckFormat.res(weak), DeckFormat.res(resists)]),
            isComing: false, accessibilityLabel: DeckFormat.sentence([name, yours ?? catalog]))
    }

    init(wEngine: CodexBoard.WEngineRow) {
        let rank = DeckRank(wEngine.rarity)
        let equipped = DeckFormat.on(wEngine.equippedCount, wearer: wEngine.wearerName,
                                     detail: wEngine.refinement.map { "R\($0)" })
        let signature = wEngine.signatureAgentName
        let stat = wEngine.secondaryStat.map { DeckLaneValue.stat(DeckFormat.stat($0), $0.name) } ?? .dash
        self.init(
            id: "wengine-\(wEngine.id)", name: wEngine.name, art: .object(wEngine.icon),
            mark: CodexArtwork.icon(for: wEngine.specialty), edge: PublicColor.muted,
            rarity: rank.map(DeckRarity.wellChip) ?? .none,
            tile: DeckTileText(nameLines: 2,
                               meta: equipped.map(DeckMeta.yours)
                                   ?? .catalog(signature.map { "Sig · \($0)" } ?? wEngine.specialty.rawValue),
                               grade: nil),
            row: DeckRowText(sub: equipped.map(DeckSubLine.lamp) ?? signature.map { .plain("\($0) signature") } ?? .none,
                             lanes: [wEngine.baseATK.map { .figure("\($0.upperBound)") } ?? .dash, stat,
                                     rank.map(DeckLaneValue.chip) ?? .dash]),
            isComing: false,
            accessibilityLabel: DeckFormat.sentence([wEngine.name, rank.map { "rank \($0.rawValue)" }, equipped]))
    }

    init(disc: CodexBoard.DriveDiscRow, face: URL?) {
        let equipped = DeckFormat.on(disc.equippedCount, wearer: disc.wearerName)
        let twoPiece = DeckFormat.twoPiece(disc.twoPieceText)
        self.init(
            id: "disc-\(disc.id)", name: disc.name, art: .discFace(face), mark: nil, edge: PublicColor.inactiveMetal,
            rarity: .none,
            tile: DeckTileText(nameLines: 2,
                               meta: DeckMeta(text: "2pc \(disc.twoPieceText)", lead: equipped == nil ? .none : .lamp,
                                              isDim: equipped == nil),
                               grade: nil),
            row: DeckRowText(sub: equipped.map(DeckSubLine.lamp) ?? .none, lanes: [.stat(twoPiece.value, twoPiece.name)]),
            isComing: false, accessibilityLabel: DeckFormat.sentence([disc.name, "2-piece \(disc.twoPieceText)", equipped]))
    }

    init(codexBangboo: CodexBoard.BangbooRow) {
        let rank = DeckRank(codexBangboo.rarity)
        let attribute = codexBangboo.attribute.flatMap { CodexArtwork.icon(for: $0) }
        let faction = codexBangboo.faction
        let factionIcon = faction.flatMap(CodexArtwork.icon(forFaction:))
        let owned = codexBangboo.ownedLevel.map { "Lv \($0) · R\(codexBangboo.ownedRank ?? 0)" }
        self.init(
            id: "codex-bangboo-\(codexBangboo.id)", name: codexBangboo.name, art: .contained(codexBangboo.art),
            mark: attribute, edge: Attribute.tint(codexBangboo.attribute), rarity: rank.map(DeckRarity.chip) ?? .none,
            tile: DeckTileText(nameLines: 2, meta: owned.map(DeckMeta.yours) ?? .catalog(faction ?? "", icon: factionIcon),
                               grade: nil),
            row: DeckRowText(sub: faction.map { .icons([factionIcon], $0) } ?? .none,
                             lanes: [.yours(owned), rank.map(DeckLaneValue.chip) ?? .dash]),
            isComing: false, accessibilityLabel: DeckFormat.sentence([codexBangboo.name, owned ?? "not owned"]))
    }

    init(codexAgent: CodexBoard.AgentRow, rarity: Rarity?, portrait: URL?, face: AgentArtFace?,
         owned: AgentsBoard.Agent?) {
        let rank = DeckRank(rarity)
        let attribute = CodexArtwork.icon(for: codexAgent.attribute, subAttribute: owned?.subAttribute)
        let faction = codexAgent.faction
        let factionIcon = faction.flatMap(CodexArtwork.icon(forFaction:))
        let yours = owned.map { "Lv \(DeckFormat.level($0.level)) · M\($0.mindscape)" }
        self.init(
            id: "codex-agent-\(codexAgent.id.rawValue)", name: codexAgent.name, art: .portrait(portrait, face),
            mark: attribute, edge: Attribute.tint(codexAgent.attribute, sub: owned?.subAttribute),
            rarity: rank.map(DeckRarity.chip) ?? .none,
            tile: DeckTileText(nameLines: 2, meta: yours.map(DeckMeta.yours) ?? .catalog(faction ?? "", icon: factionIcon),
                               grade: nil),
            row: DeckRowText(sub: .icons([attribute] + (faction == nil ? [] : [factionIcon]),
                                         faction ?? codexAgent.attribute.rawValue),
                             lanes: [.yours(yours), rank.map(DeckLaneValue.chip) ?? .dash]),
            isComing: false, accessibilityLabel: DeckFormat.sentence([codexAgent.name, yours ?? "not owned"]))
    }
}

enum DeckFormat {
    static let ungraded = "–"

    static func level(_ level: Int) -> String { level > 0 ? "\(level)" : "–" }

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

    static func stat(_ stat: WEngineCodexEntry.SecondaryStat) -> String {
        let value = stat.values.upperBound
        let figure = value.rounded() == value ? "\(Int(value))" : value.formatted(.number.precision(.fractionLength(1)))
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
