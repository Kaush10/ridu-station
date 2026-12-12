import StationCore
import StationDesignKit
import SwiftUI

/// Where the Agents Top Drawer can send you. AgentsScreen decides how each one opens.
enum AgentsDrawerPlace: Hashable {
    case build(AgentID)
    case history(AgentID)
    /// Starred agents side by side; with fewer than two starred, select mode opens to pick them.
    case compare([AgentID])
    case bangboos
    case domains
    case kit(String)
    case account
}

/// 03.2 Medium answers "how well is my roster built?"; 03.3 Expanded keeps it and adds the roster's numbers and the
/// Go to jumps. Content is set with the detent: nothing staggers or rises.
struct AgentsInstrument: View {
    let board: AgentsBoard
    let expanded: Bool
    let reading: Bool
    let format: EndgameFormat
    var doubleDropEnds: Date?
    var now = Date()
    let go: (AgentsDrawerPlace) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if board.source == .none && !reading {
                AgentsDrawerRow(title: "Connect an account to grade builds", detail: "Kits stay open without one") {
                    Image(systemName: "person.crop.circle.badge.plus")
                        .publicText(PublicTextStyle(22, .medium, color: PublicColor.muted, maxScale: 1.2))
                }
                .jump(to: .account, go: go)
                .padding(.horizontal, 4)
            } else {
                let grades = board.gradeOverview
                AgentsGradeFigures(board: board, grades: grades)
                AgentsGradeHistogram(grades: grades, lit: !reading)
                if !grades.upgradeNext.isEmpty {
                    AgentsUpgradeNext(board: board, upgrades: grades.upgradeNext, go: go)
                }
            }
            if expanded {
                AgentsWells(board: board)
                if !board.agents.isEmpty { AgentsReadiness(board: board) }
                AgentsGoTo(board: board, format: format, doubleDropEnds: doubleDropEnds, now: now, go: go)
            }
        }
        .padding(EdgeInsets(top: 14, leading: PublicMetric.gutter, bottom: 4, trailing: PublicMetric.gutter))
    }
}

private enum DrawerStyle {
    static let kicker = PublicTextStyle(11, .bold, tracking: 0.1, color: PublicColor.muted, maxScale: 1.3)
    static let average = PublicTextStyle(44, .heavy, expanded: true, tracking: -0.02, maxScale: 1.2)
    static let averageUnit = PublicTextStyle(15, color: PublicColor.detail, maxScale: 1.3)
    static let graded = PublicTextStyle(15, .semibold, tabular: true, maxScale: 1.3)
    static let short = PublicTextStyle(13, color: PublicColor.muted, maxScale: 1.3)
    static let note = PublicTextStyle(12, color: PublicColor.faint, maxScale: 1.3)
    static let name = PublicTextStyle(16, .semibold, maxScale: 1.3)
    static let step = PublicTextStyle(13, .heavy, expanded: true, color: PublicColor.detail, maxScale: 1.3)
    static let rolls = PublicTextStyle(15, .semibold, tabular: true, maxScale: 1.3)
    static let rowTitle = PublicTextStyle(15, .semibold, maxScale: 1.3)
    static let rowDetail = PublicTextStyle(13, color: PublicColor.muted, maxScale: 1.3)
    static let divider = Color(rgba: 0xFFFFFF0F)
    static let avatarRing = AgentsStyle.drawerAvatarRing
    static let countGlow = Color(rgba: 0x8DFF9E66)
    static let cellsPerColumn = 6
    static let averageRadius: CGFloat = 4
    static let cellOn = PublicSurface(shape: .rounded(PublicRadius.pip), paints: [.solid(PublicColor.lcdInk)],
                                      shadows: [.outer(0, 0, 6, 0, 0x8DFF9E59)])
    static let cellOff = PublicSurface(shape: .rounded(PublicRadius.pip), paints: [.solid(AgentsStyle.lcdCellOff)],
                                       shadows: [.inset(0, 0, 0, 1, 0xFFFFFF08)])
    static let lampOn = PublicSurface(shape: .capsule, paints: [.solid(PublicColor.lampGreen)],
                                      shadows: [.outer(0, 0, 6, 0, 0x1FDC4A99)])
    static let lampOff = PublicSurface(shape: .capsule, paints: [.solid(PublicColor.lampOff)])
}

private struct AgentsGradeFigures: View {
    let board: AgentsBoard
    let grades: AgentsGradeOverview

    var body: some View {
        let short = board.count - board.fullBuilds
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text("BUILD GRADES").publicText(DrawerStyle.kicker)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(grades.averageTier?.rawValue ?? "–").publicText(DrawerStyle.average)
                    Text("average").publicText(DrawerStyle.averageUnit)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(grades.gradedCount) of \(board.count) graded").publicText(DrawerStyle.graded)
                if short > 0 {
                    Text("\(short) still short of 6 discs").publicText(DrawerStyle.short)
                }
            }
            .lineLimit(1)
            .padding(.bottom, 5)
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }
}

/// The LCD histogram: one lit cell per graded agent in each tier, up to six, with the count above and the tier under.
private struct AgentsGradeHistogram: View {
    let grades: AgentsGradeOverview
    let lit: Bool

    var body: some View {
        HStack(alignment: .bottom) {
            ForEach(grades.histogram, id: \.tier) { column in
                self.column(column.tier, count: lit ? column.count : 0)
                if column.tier != grades.histogram.last?.tier { Spacer(minLength: 0) }
            }
        }
        .padding(EdgeInsets(top: 14, leading: 14, bottom: 12, trailing: 14))
        .background { PublicSurface.well(radius: PublicRadius.instrument).equatable() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(grades.histogram.filter { $0.count > 0 }.map { "\($0.count) \($0.tier.rawValue)" }
            .joined(separator: ", "))
    }

    private func column(_ tier: BuildGrade.Tier, count: Int) -> some View {
        let average = lit && tier == grades.averageTier
        return VStack(spacing: 7) {
            Text("\(count)")
                .fixedPublicFont(.lcd(12, .bold))
                .foregroundStyle(count > 0 ? PublicColor.lcdInk : AgentsStyle.lcdCountOff)
                .publicGlow(count > 0 ? DrawerStyle.countGlow : .clear, radius: 3)
            VStack(spacing: 3) {
                ForEach(0..<DrawerStyle.cellsPerColumn, id: \.self) { row in
                    cell(on: DrawerStyle.cellsPerColumn - row <= count)
                }
            }
            Text(tier.rawValue)
                .fixedPublicFont(.lcd(11, .bold))
                .tracking(11 * 0.04)
                .foregroundStyle(average ? PublicColor.text : count > 0 ? PublicColor.detail : PublicColor.dimMetal)
                .padding(.horizontal, average ? 6 : 0)
                .padding(.vertical, 1)
                .background { if average { RoundedRectangle(cornerRadius: DrawerStyle.averageRadius).fill(PublicColor.bezel) } }
                .fixedSize()
        }
        .frame(width: 44)
    }

    private func cell(on: Bool) -> some View {
        (on ? DrawerStyle.cellOn : DrawerStyle.cellOff).equatable().frame(width: 28, height: 7)
    }
}

private struct AgentsUpgradeNext: View {
    let board: AgentsBoard
    let upgrades: [AgentsGradeOverview.Upgrade]
    let go: (AgentsDrawerPlace) -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("UPGRADE NEXT").publicText(DrawerStyle.kicker)
                Spacer(minLength: 8)
                Text("eff. rolls to the next tier").publicText(DrawerStyle.note).lineLimit(1)
            }
            .padding(.bottom, 4)
            ForEach(upgrades, id: \.agentID) { upgrade in
                if let agent = board.agent(upgrade.agentID) {
                    row(agent, upgrade, last: upgrade == upgrades.last)
                }
            }
        }
        .padding(.horizontal, 4)
    }

    private func row(_ agent: AgentsBoard.Agent, _ upgrade: AgentsGradeOverview.Upgrade, last: Bool) -> some View {
        let next = BuildGrade.Tier.allCases.first { $0 > upgrade.currentTier }
        let rolls = AgentsFormat.rolls(upgrade.rollsToNextTier)
        return TopDrawerJump(to: AgentsDrawerPlace.build(agent.id), go: go) {
            HStack(spacing: 12) {
                AgentsOnDeckAvatar(avatar: AgentsOnDeck.avatar(agent), size: 36, ring: DrawerStyle.divider)
                Text(agent.name).publicText(DrawerStyle.name).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                let arrow = Text(" → ").foregroundStyle(PublicColor.faint).fontWeight(.regular)
                let nextTier = Text(next?.rawValue ?? "").foregroundStyle(PublicColor.text)
                Text("\(upgrade.currentTier.rawValue)\(arrow)\(nextTier)")
                    .publicText(DrawerStyle.step)
                    .lineLimit(1)
                    .frame(width: 72, alignment: .leading)
                Text(rolls).publicText(DrawerStyle.rolls).frame(width: 64, alignment: .trailing)
                DrawerChevron()
            }
            .frame(height: 52)
            .overlay(alignment: .bottom) { if !last { DrawerStyle.divider.frame(height: 1) } }
            .contentShape(.rect)
        }
        .buttonStyle(AgentsPressStyle())
        .accessibilityLabel("\(agent.name), \(upgrade.currentTier.rawValue) to \(next?.rawValue ?? ""), \(rolls) rolls")
    }
}

private struct AgentsGoTo: View {
    let board: AgentsBoard
    let format: EndgameFormat
    let doubleDropEnds: Date?
    let now: Date
    let go: (AgentsDrawerPlace) -> Void

    var body: some View {
        let starred = board.starredAgents
        let changed = board.agents.compactMap { agent in agent.changedAt.map { (agent, $0) } }.max { $0.1 < $1.1 }
        VStack(alignment: .leading, spacing: 0) {
            Text("GO TO").publicText(DrawerStyle.kicker).padding(.bottom, 2)
            AgentsDrawerRow(title: starred.isEmpty ? "Star up to 4 to compare" : "Compare starred",
                            detail: starred.isEmpty ? "Pick agents to see side by side"
                                : starred.map(\.name).joined(separator: " · ")) {
                avatars(starred.prefix(3).map(AgentsOnDeck.avatar))
            }
            .jump(to: .compare(starred.map(\.id)), go: go)
            if !board.bangboos.isEmpty {
                AgentsDrawerRow(title: "Bangboos",
                                detail: "\(board.bangboos.count) owned · \(board.bangboosAtSixty) at Lv 60") {
                    avatars(board.bangboos.prefix(3).map { AgentsOnDeck.Avatar(art: $0.art, face: nil) })
                }
                .jump(to: .bangboos, go: go)
            }
            if let domain = board.domain {
                AgentsDrawerRow(title: "Area Patrol · \(domain.name)", lamp: doubleDropEnds != nil,
                                detail: doubleDropEnds.map { "Double drops · \(EndgameFormat.spanText($0.timeIntervalSince(now))) left" }
                                    ?? AgentsFormat.domainDetail(domain, starred: starred.count)) {
                    HStack(spacing: -6) { ForEach(domain.sets.prefix(2), id: \.id) { AgentsDiscGlyph(set: $0.name, size: 32) } }
                }
                .jump(to: .domains, go: go)
            }
            if let (agent, at) = changed {
                AgentsChangedRow(agent: agent, changedAt: at, format: format)
                    .jump(to: .history(agent.id), go: go)
            }
            if let first = board.coming.first {
                AgentsDrawerRow(title: "Coming · from \(format.dayMonth(first.opens))",
                                detail: board.coming.map(\.name).joined(separator: " · ")) {
                    avatars(board.coming.prefix(2).map { AgentsOnDeck.Avatar(art: $0.art, face: $0.face) },
                            names: board.coming.prefix(2).map(\.name))
                        .opacity(0.62)
                }
                .jump(to: .kit(first.name), go: go, last: true)
            }
        }
        .padding(.top, 4)
        .padding(.horizontal, 4)
    }

    private func avatars(_ faces: [AgentsOnDeck.Avatar], names: [String] = []) -> some View {
        HStack(spacing: -10) {
            ForEach(Array(faces.enumerated()), id: \.offset) { index, face in
                if face.art == nil, index < names.count {
                    Text(AgentsPortrait.monogram(names[index]).uppercased())
                        .publicText(PublicTextStyle(10, .heavy, expanded: true, color: PublicColor.muted, maxScale: 1))
                        .frame(width: 28, height: 28)
                        .background(PublicColor.recess, in: .circle)
                        .background { Circle().fill(DrawerStyle.avatarRing).padding(-2) }
                } else {
                    AgentsOnDeckAvatar(avatar: face, size: 28, ring: DrawerStyle.avatarRing)
                }
            }
        }
    }
}

/// The latest changed build and how far its grade moved since the baseline the history compares against.
private struct AgentsChangedRow: View {
    let agent: AgentsBoard.Agent
    let changedAt: Date
    let format: EndgameFormat
    @Environment(PublicStation.self) private var station

    var body: some View {
        let history = BuildHistoryBoard(station.inputs, agent: agent.id)
        let delta = history?.delta.flatMap { abs($0) >= 0.05 ? $0 : nil }
        let tier = agent.tier?.rawValue ?? "Ungraded"
        let sign = delta.map { " · " + ($0 > 0 ? "+" : "\u{2212}") } ?? ""
        let amount = Text(delta.map { abs($0).formatted(.number.precision(.fractionLength(1)).locale(EndgameFormat.locale)) } ?? "")
            .foregroundStyle(delta.map { $0 > 0 ? PublicColor.up : PublicColor.down } ?? PublicColor.muted)
        let since = history?.baseline.map { delta == nil ? "" : " since \(format.dayMonth($0.takenAt))" } ?? ""
        AgentsDrawerRow(title: "\(agent.name) · changed \(format.dayMonth(changedAt))",
                        detail: Text("\(tier)\(sign)\(amount)\(since)")) {
            AgentsOnDeckAvatar(avatar: AgentsOnDeck.avatar(agent), size: 28, ring: DrawerStyle.avatarRing)
        }
    }
}

/// A Go to row: a fixed 64 pt art slot so every row's text shares one lane, the fact, and a chevron.
private struct AgentsDrawerRow<Art: View>: View {
    let title: String
    var lamp: Bool?
    let detail: Text
    @ViewBuilder let art: Art

    init(title: String, lamp: Bool? = nil, detail: String, @ViewBuilder art: () -> Art) {
        self.init(title: title, lamp: lamp, detail: Text(detail), art: art)
    }

    init(title: String, lamp: Bool? = nil, detail: Text, @ViewBuilder art: () -> Art) {
        self.title = title
        self.lamp = lamp
        self.detail = detail
        self.art = art()
    }

    var body: some View {
        HStack(spacing: 12) {
            art.frame(width: 64, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).publicText(DrawerStyle.rowTitle).lineLimit(1)
                HStack(spacing: 6) {
                    if let lamp {
                        (lamp ? DrawerStyle.lampOn : DrawerStyle.lampOff).equatable().frame(width: 6, height: 6)
                    }
                    detail.publicText(DrawerStyle.rowDetail).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            DrawerChevron()
        }
        .frame(height: 50)
        .contentShape(.rect)
    }
}

private extension View {
    /// A Go to row as a jump, with the hairline under every row but the last.
    func jump(to place: AgentsDrawerPlace, go: @escaping (AgentsDrawerPlace) -> Void, last: Bool = false) -> some View {
        TopDrawerJump(to: place, go: go) {
            overlay(alignment: .bottom) { if !last { DrawerStyle.divider.frame(height: 1) } }
        }
        .buttonStyle(AgentsPressStyle())
    }
}

/// The Top Drawers' row chevron as Paper 03.3 draws it: `M1.5 1.5l5 5-5 5` in an 8×13 box, a 2 pt round stroke in
/// faint. It grows with Dynamic Type up to 1.2×, like the row beside it. The row, not the chevron, is the target.
struct DrawerChevron: View {
    @ScaledMetric(relativeTo: .footnote) private var scale: CGFloat = 1

    var body: some View {
        let scale = min(scale, 1.2)
        DrawerChevronPath()
            .stroke(PublicColor.faint, style: StrokeStyle(lineWidth: 2 * scale, lineCap: .round, lineJoin: .round))
            .frame(width: 8 * scale, height: 13 * scale)
            .accessibilityHidden(true)
    }
}

nonisolated private struct DrawerChevronPath: Shape {
    func path(in rect: CGRect) -> Path {
        let x = rect.width / 8, y = rect.height / 13
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + 1.5 * x, y: rect.minY + 1.5 * y))
        path.addLine(to: CGPoint(x: rect.minX + 6.5 * x, y: rect.minY + 6.5 * y))
        path.addLine(to: CGPoint(x: rect.minX + 1.5 * x, y: rect.minY + 11.5 * y))
        return path
    }
}

private struct AgentsWells: View {
    let board: AgentsBoard

    var body: some View {
        HStack(spacing: 8) {
            well("S-rank", board.source == .none ? nil : board.count(of: Rarity.s), tick: PublicColor.rankS)
            well("A-rank", board.source == .none ? nil : board.count(of: Rarity.a), tick: PublicColor.rankA)
            well("Bangboos", board.bangboos.isEmpty ? nil : board.bangboos.count, tick: nil)
        }
    }

    private func well(_ label: String, _ figure: Int?, tick: Color?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if let tick { Capsule().fill(tick).frame(width: 12, height: 3) }
                Text(label).publicText(AgentsStyle.wellLabel).lineLimit(1)
            }
            if let figure {
                PublicFigure(String(figure), style: AgentsStyle.wellFigure)
            } else {
                Text("–").publicText(AgentsStyle.wellDash)
            }
        }
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 11, trailing: 12))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { surface(lit: figure != nil).equatable() }
        .accessibilityElement(children: .combine)
    }

    /// A dashed well sits flush: Paper a1FZW drops the lit lower edge.
    private func surface(lit: Bool) -> PublicSurface {
        var surface = PublicSurface.well(radius: PublicRadius.instrument)
        if !lit { surface.shadows.removeAll { !$0.inset } }
        return surface
    }
}

private struct AgentsReadiness: View {
    let board: AgentsBoard

    var body: some View {
        VStack(spacing: 10) {
            row("Full 6-disc builds", board.fullBuilds, of: " of \(board.count)")
            if board.signatureEngines.of > 0 {
                row("Signature W-Engines", board.signatureEngines.count, of: " of \(board.signatureEngines.of) S")
            }
            if let core = board.coreSkillF { row("Core skill F", core.count, of: " of \(core.of)") }
        }
        .padding(EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14))
        .background { PublicSurface.well(radius: PublicRadius.drawerTile).equatable() }
    }

    private func row(_ title: String, _ figure: Int, of: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).publicText(AgentsStyle.readinessTitle).lineLimit(1)
            Spacer(minLength: 8)
            PublicFigure("\(figure)", unit: of, style: AgentsStyle.readinessFigure, unitStyle: AgentsStyle.readinessUnit)
        }
        .accessibilityElement(children: .combine)
    }
}

struct AgentsPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.publicPressed(configuration.isPressed, release: PublicMotion.passLatch)
    }
}
