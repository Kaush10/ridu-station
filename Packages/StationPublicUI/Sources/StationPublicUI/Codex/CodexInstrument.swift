import Observation
import StationCore
import StationDesignKit
import SwiftUI

/// Where the Codex Top Drawer can send you: a companion sheet, or another category of the Codex itself.
enum CodexDrawerPlace: Hashable {
    case sheet(CodexSheetRoute)
    case category(CodexCategory)
}

/// The next Deadly Assault lineup, matched to the Codex's boss rows.
struct CodexNextCycle: Hashable {
    let opens: Date
    let bosses: [CodexBoard.BossRow]

    /// 08.14: a next-cycle boss opens its dossier on Boss Intel. The catalog lineup carries no cycle id yet.
    static func place(of boss: CodexBoard.BossRow) -> CodexDrawerPlace {
        .sheet(.bossDossier(bossName: boss.name, tab: .bossIntel))
    }

    /// What VoiceOver adds after a next-cycle boss's name: the row's header and date, and the weakness its icon shows.
    static func spoken(opens: String, weakness: Attribute?) -> String {
        ["Next cycle from \(opens)", weakness.map { "Weak to \($0.rawValue)" }].compactMap(\.self).joined(separator: ", ")
    }
}

/// 03.6 Medium answers "what matters this cycle?"; 03.7 Expanded keeps it and adds the next cycle, a switchboard of
/// every category, and the coming kits. Content is set with the detent: nothing staggers or rises.
struct CodexInstrument: View {
    let board: CodexBoard
    let category: CodexCategory
    let next: CodexNextCycle?
    let linked: Bool
    let expanded: Bool
    var readingCycle = false
    let fill: CodexSwitchFill
    let go: (CodexDrawerPlace) -> Void

    var body: some View {
        let format = EndgameFormat(region: board.region)
        VStack(alignment: .leading, spacing: 12) {
            if let cycle = board.cycle {
                Text("DEADLY ASSAULT · ENDS \(format.dayMonthClock(cycle.endsAt).uppercased())").publicText(CodexDrawerStyle.kicker)
                CodexCycleFigures(cycle: cycle, trials: board.trials.count, linked: linked, region: board.region)
                CodexTrialCards(bosses: board.trials, cycleId: cycle.brief.cycleId, linked: linked, go: go)
                if !cycle.brief.selectableBuffs.isEmpty {
                    CodexStageBuffsJump(cycle: cycle, go: go)
                }
            } else if let next {
                Text("NEXT CYCLE · FROM \(format.weekday(next.opens).uppercased()) \(format.dayMonthClock(next.opens).uppercased())")
                    .publicText(CodexDrawerStyle.kicker)
                CodexTrialCards(bosses: next.bosses, cycleId: nil, linked: false, go: go)
            } else if readingCycle {
                CodexLoadingStatus(subject: "Deadly Assault cycle")
            } else {
                Text("DEADLY ASSAULT · NO LIVE CYCLE").publicText(CodexDrawerStyle.kicker)
            }
            if expanded {
                if let next, board.cycle != nil {
                    CodexNextCycleRow(next: next, format: format, go: go)
                }
                CodexSwitchboard(board: board, category: category, fill: fill, linked: linked, go: go)
                if let first = board.coming.first {
                    CodexComingJump(coming: board.coming, format: format, place: .sheet(.agentKit(name: first.name)), go: go)
                }
            }
        }
        .padding(EdgeInsets(top: 14, leading: PublicMetric.gutter, bottom: 4, trailing: PublicMetric.gutter))
    }
}

private enum CodexDrawerStyle {
    static let kicker = PublicTextStyle(11, .bold, tracking: 0.1, color: PublicColor.muted, maxScale: 1.3)
    static let countdown = PublicTextStyle(34, .heavy, expanded: true, tracking: -0.02, tabular: true, maxScale: 1.2)
    static let countdownUnit = PublicTextStyle(15, color: PublicColor.detail, maxScale: 1.3)
    static let stars = PublicTextStyle(15, .semibold, tabular: true, maxScale: 1.3)
    static let score = PublicTextStyle(13, color: PublicColor.muted, maxScale: 1.3)
    static let bossName = PublicTextStyle(15, .semibold, maxScale: 1.2)
    static let bossStars = PublicTextStyle(11, .bold, tracking: 0.08, maxScale: 1.2)
    static let rowTitle = PublicTextStyle(15, .semibold, maxScale: 1.3)
    static let rowDetail = PublicTextStyle(12, .medium, color: PublicColor.muted, maxScale: 1.3)
    static let nextName = PublicTextStyle(13, .semibold, color: PublicColor.figureDim, maxScale: 1.2)
    static let tileFigure = PublicTextStyle(20, .bold, expanded: true, tracking: -0.02, tabular: true, maxScale: 1.2)
    static let tileTitle = PublicTextStyle(12.5, .semibold, maxScale: 1.2)
    static let tileDetail = PublicTextStyle(11, .medium, maxScale: 1.2)
    static let monogram = PublicTextStyle(10, .heavy, expanded: true, color: PublicColor.muted, maxScale: 1)
    static let cardEdge = Color(rgba: 0xFFFFFF0F)
    static let tileOn = PublicSurface(shape: .rounded(PublicRadius.instrument), paints: [.solid(PublicColor.bezel)],
                                      shadows: [.inset(0, 1, 0, 0, 0xFFFFFF14)])
}

private struct CodexCycleFigures: View {
    let cycle: CodexBoard.Cycle
    let trials: Int
    let linked: Bool
    let region: ServerRegion
    @Environment(PublicStation.self) private var station
    @Environment(\.publicHeadDrawerOpen) private var drawerOpen

    var body: some View {
        HStack(alignment: .bottom) {
            VisibleClock(.everyMinute, enabled: drawerOpen) {
                let countdown = cycle.brief.countdown(at: station.now(), region: region)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    // The C6 countdown reads "ENDS SAT 04:00 · 18H 19M"; the drawer sets its time left large.
                    Text(countdown.components(separatedBy: " · ").last?.lowercased() ?? countdown)
                        .publicText(CodexDrawerStyle.countdown)
                    Text("left").publicText(CodexDrawerStyle.countdownUnit)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(countdown.lowercased())
            }
            Spacer(minLength: 8)
            if linked {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(cycle.stars == nil ? "☆" : "★") \(cycle.stars ?? 0) of \(3 * trials)")
                        .publicText(CodexDrawerStyle.stars)
                    if let score = cycle.score {
                        Text(scoreLine(score)).publicText(CodexDrawerStyle.score)
                    }
                }
                .lineLimit(1)
                .padding(.bottom, 3)
            }
        }
        .padding(.horizontal, 4)
    }

    private func scoreLine(_ score: Int) -> String {
        guard let rank = cycle.rankPercent, rank > 0 else { return EndgameFormat.number(score) }
        let percent = rank.formatted(.number.precision(.fractionLength(0...1)).locale(EndgameFormat.locale))
        return "\(EndgameFormat.number(score)) · top \(percent)%"
    }
}

/// The trial bosses in stage order: cutout art under CRT glass, the official weakness icon, and the account's stars.
private struct CodexTrialCards: View {
    let bosses: [CodexBoard.BossRow]
    let cycleId: String?
    let linked: Bool
    let go: (CodexDrawerPlace) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(bosses.prefix(3)) { boss in
                let place = cycleId.map { CodexDrawerPlace.sheet(.bossDossier(bossName: boss.name, cycleId: $0)) }
                    ?? CodexNextCycle.place(of: boss)
                TopDrawerJump(to: place, go: go) {
                    card(boss)
                }
                .buttonStyle(AgentsPressStyle())
            }
        }
    }

    private func card(_ boss: CodexBoard.BossRow) -> some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [PublicColor.bezel, PublicColor.recess], startPoint: .top, endPoint: .bottom)
            PublicRemoteImage(boss.art, focus: UnitPoint(x: 0.5, y: 0.15))
                .frame(height: 132)
                .frame(maxHeight: .infinity, alignment: .top)
            LinearGradient(stops: [.init(color: PublicColor.recess.opacity(0), location: 0),
                                   .init(color: PublicColor.recess.opacity(0.9), location: 0.5),
                                   .init(color: PublicColor.recess, location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 108)
                .frame(maxHeight: .infinity, alignment: .bottom)
            VStack(alignment: .leading, spacing: 5) {
                Text(boss.name).fontWidth(.condensed).publicText(CodexDrawerStyle.bossName)
                    .bossNameFit(BossNameFit(boss.name, lines: 3, minimumScale: 0.8))
                HStack {
                    OfficialIcon(boss.weaknesses.first, size: 18)
                    Spacer(minLength: 4)
                    if linked {
                        stars(boss.stars)
                    }
                }
            }
            .padding(10)
        }
        .frame(height: 172)
        .frame(maxWidth: .infinity)
        .clipShape(.rect(cornerRadius: PublicRadius.banner))
        .crtGlass(radius: PublicRadius.banner, depth: .card)
        .overlay { RoundedRectangle(cornerRadius: PublicRadius.banner).strokeBorder(CodexDrawerStyle.cardEdge, lineWidth: 1) }
        .contentShape(.rect(cornerRadius: PublicRadius.banner))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([boss.name, boss.stars.map { "\($0) of 3 stars" } ?? (linked ? "not run" : "")]
            .filter { !$0.isEmpty }.joined(separator: ", "))
    }

    @ViewBuilder
    private func stars(_ stars: Int?) -> some View {
        if let stars {
            let unearned = Text(String(repeating: "★", count: max(0, 3 - stars))).foregroundStyle(PublicColor.inactiveMetal)
            Text("\(String(repeating: "★", count: stars))\(unearned)")
                .publicText(CodexDrawerStyle.bossStars)
        } else {
            Text("not run").publicText(CodexDrawerStyle.bossStars.colored(PublicColor.muted))
        }
    }
}

/// The native Liquid Glass button to the Stage buffs sheet. The system draws the glass, press and highlight; only the
/// label is styled.
private struct CodexStageBuffsJump: View {
    let cycle: CodexBoard.Cycle
    let go: (CodexDrawerPlace) -> Void

    var body: some View {
        TopDrawerJump(to: .sheet(.stageBuffs(cycleId: cycle.brief.cycleId)), go: go) {
            HStack(spacing: 12) {
                HStack(spacing: -4) {
                    ForEach(Array(cycle.buffIcons.prefix(3).enumerated()), id: \.offset) { _, icon in
                        OfficialIcon(url: icon, size: 22)
                            .clipShape(.circle)
                            .background { Circle().fill(PublicColor.unlit).padding(-2) }
                    }
                }
                .frame(width: 58, alignment: .leading)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Stage buffs").publicText(CodexDrawerStyle.rowTitle)
                    Text(cycle.brief.selectableBuffs.map(\.name).joined(separator: " · "))
                        .publicText(CodexDrawerStyle.rowDetail)
                        .minimumScaleFactor(0.85)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                DrawerChevron()
            }
            // The glass style adds its own content insets; these bring the row to Paper's 54 pt and 12 pt sides.
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity, minHeight: 41)
        }
        .buttonStyle(.glass(.station))
        .buttonBorderShape(.roundedRectangle(radius: PublicRadius.drawerTile))
    }
}

private struct CodexNextCycleRow: View {
    let next: CodexNextCycle
    let format: EndgameFormat
    let go: (CodexDrawerPlace) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("NEXT CYCLE").publicText(CodexDrawerStyle.kicker)
                Spacer(minLength: 8)
                Text("from \(format.dayMonthClock(next.opens))").publicText(CodexDrawerStyle.rowDetail)
            }
            HStack(spacing: 8) {
                ForEach(next.bosses.prefix(3)) { boss in
                    let name = boss.shortName.isEmpty ? boss.name : boss.shortName
                    TopDrawerJump(to: CodexNextCycle.place(of: boss), go: go) {
                        HStack(spacing: 8) {
                            PublicRemoteImage(boss.art, focus: UnitPoint(x: 0.5, y: 0.2),
                                              knownSize: CGSize(width: 44, height: 52))
                                .frame(width: 44, height: 52).clipped()
                            VStack(alignment: .leading, spacing: 3) {
                                Text(name).fontWidth(.condensed)
                                    .publicText(CodexDrawerStyle.nextName)
                                    .bossNameFit(BossNameFit(name, lines: 2, minimumScale: 0.85))
                                OfficialIcon(boss.weaknesses.first, size: 16)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.trailing, 8)
                        .frame(maxWidth: .infinity, minHeight: 52, maxHeight: 52)
                        .background { PublicSurface.well(radius: PublicRadius.instrument).equatable() }
                        .clipShape(.rect(cornerRadius: PublicRadius.instrument))
                        .contentShape(.rect(cornerRadius: PublicRadius.instrument))
                    }
                    .buttonStyle(AgentsPressStyle())
                    .accessibilityLabel(name)
                    .accessibilityValue(CodexNextCycle.spoken(opens: format.dayMonthClock(next.opens),
                                                              weakness: boss.weaknesses.first))
                }
            }
        }
    }
}

/// The switchboard tile a Top Drawer jump has filled, until the head lands and the page switches (08.14). Only the
/// switchboard reads it, so a tap redraws the tiles and not the page under the head.
@Observable final class CodexSwitchFill {
    private(set) var category: CodexCategory?
    private(set) var taps = 0

    /// Fills `next`'s tile and jumps: the page switches once the head lands, and the tile empties if the jump is dropped.
    @discardableResult
    func jump(to next: CodexCategory, on navigation: PublicNavigation, reduceMotion: Bool,
              switchPage: @escaping () -> Void) -> Task<Void, Never>? {
        category = next
        taps += 1
        let tap = taps
        return navigation.jump(from: .codex, reduceMotion: reduceMotion, dropped: { [weak self] in
            if let self, taps == tap { category = nil }
        }) { [weak self] in
            self?.category = nil
            switchPage()
        }
    }
}

/// Every category with its size and what is yours. The current category is filled; a tap fills its tile and switches
/// the page to it once the head lands (03.7, 08.16).
private struct CodexSwitchboard: View {
    let board: CodexBoard
    let category: CodexCategory
    let fill: CodexSwitchFill
    let linked: Bool
    let go: (CodexDrawerPlace) -> Void

    var body: some View {
        let shown = fill.category ?? category
        VStack(alignment: .leading, spacing: 8) {
            Text("GO TO").publicText(CodexDrawerStyle.kicker)
            HStack(spacing: 6) {
                ForEach(CodexCategory.allCases, id: \.self) { item in
                    TopDrawerJump(to: .category(item), go: go) { tile(item, on: item == shown) }
                        .buttonStyle(AgentsPressStyle())
                        // Outside the press, so the tapped tile shows its fill at full strength on the frame it fills.
                        .background {
                            if item == shown { CodexDrawerStyle.tileOn.equatable() }
                        }
                        .accessibilityAddTraits(item == shown ? .isSelected : [])
                }
            }
        }
        .sensoryFeedback(PublicHaptics.segment, trigger: fill.taps)
    }

    private func tile(_ item: CodexCategory, on: Bool) -> some View {
        let yours = linked || item == .bosses ? board.yours(item) : 0
        return VStack(alignment: .leading, spacing: 2) {
            Text("\(CodexScreen.counts(board)[item] ?? 0)")
                .publicText(CodexDrawerStyle.tileFigure, color: on ? PublicColor.text : PublicColor.figureDim)
            Text(item == .driveDiscs ? "Disc sets" : item.title).fontWidth(.condensed)
                .publicText(CodexDrawerStyle.tileTitle, color: on ? PublicColor.text : PublicColor.figureDim)
            if yours > 0 {
                Text(item == .bosses ? "\(yours) live" : "\(yours) yours")
                    .publicText(CodexDrawerStyle.tileDetail, color: on ? PublicColor.detail : PublicColor.muted)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(EdgeInsets(top: 9, leading: 9, bottom: 6, trailing: 8))
        .frame(maxWidth: .infinity, minHeight: 70, alignment: .topLeading)
        .background {
            if !on { PublicSurface.well(radius: PublicRadius.instrument).equatable() }
        }
        .contentShape(.rect(cornerRadius: PublicRadius.instrument))
        // The press springs back on the same release that fills the tile; filling never rides that spring, or the
        // fading well covers the fill until the head is already closing.
        .animation(nil, value: on)
    }
}

struct CodexComingJump: View {
    let coming: [CodexBoard.ComingRow]
    let format: EndgameFormat
    let place: CodexDrawerPlace
    let go: (CodexDrawerPlace) -> Void

    /// 03.7: "New kits · from 12 Dec" once the catalog knows a release day (the earliest), "New kits" until then.
    static func detail(_ coming: [CodexBoard.ComingRow], format: EndgameFormat) -> String {
        guard let opens = coming.compactMap(\.opens).min() else { return "New kits" }
        return "New kits · from \(format.dayMonth(opens))"
    }

    var body: some View {
        TopDrawerJump(to: place, go: go) {
            HStack(spacing: 10) {
                HStack(spacing: 2) {
                    ForEach(coming.prefix(2)) { kit in
                        Group {
                            if kit.portrait != nil {
                                AgentsOnDeckAvatar(avatar: AgentsOnDeck.Avatar(art: kit.portrait, face: kit.face), size: 29,
                                                   ring: .clear)
                            } else {
                                Text(AgentsPortrait.monogram(kit.name).uppercased()).publicText(CodexDrawerStyle.monogram)
                                    .frame(width: 29, height: 29)
                                    .background(PublicColor.bezel, in: .circle)
                            }
                        }
                    }
                }
                .opacity(0.62)
                .frame(width: 60, alignment: .leading)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(coming.map { $0.name.split(separator: " ").first.map(String.init) ?? $0.name }.joined(separator: " · "))
                        .publicText(CodexDrawerStyle.rowTitle)
                    Text(Self.detail(coming, format: format)).publicText(CodexDrawerStyle.rowDetail)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                DrawerChevron()
            }
            .padding(.leading, 10)
            .padding(.trailing, 12)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background { PublicSurface.well(radius: PublicRadius.drawerTile).equatable() }
            .contentShape(.rect(cornerRadius: PublicRadius.drawerTile))
        }
        .buttonStyle(AgentsPressStyle())
    }
}

/// A boss name wraps only between words: a one-word name keeps to one line and shrinks to fit instead of splitting.
struct BossNameFit: Equatable {
    let lines: Int
    let minimumScale: CGFloat

    init(_ name: String, lines: Int, minimumScale: CGFloat) {
        let oneWord = !name.contains(" ")
        self.lines = oneWord ? 1 : lines
        self.minimumScale = oneWord ? 0.6 : minimumScale
    }
}

private extension View {
    func bossNameFit(_ fit: BossNameFit) -> some View {
        lineLimit(fit.lines).minimumScaleFactor(fit.minimumScale)
    }
}
