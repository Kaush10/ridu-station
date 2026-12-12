import StationCore
import StationDesignKit
import SwiftUI

struct BuildSheet: View {
    let agent: AgentID
    let root: PublicRoot
    @State var tab: BuildTab
    @State private var currentAgent: AgentID?
    @State private var expandRequested = false
    @Environment(PublicStation.self) private var station

    var body: some View {
        let id = currentAgent ?? agent
        if let board = BuildBoard(station.inputs, agent: id) {
            StationDrawer(.overhang, layout: .plain, prefersFull: tab != .overview || expandRequested || AgentDrawerFixture.fullBuild) {
                BuildDrawerContent(board: board, root: root, tab: $tab, expandRequested: $expandRequested,
                                   onStep: { currentAgent = $0 })
            }
            .task(id: station.inputs.roster?.agents?.value.contains(where: { $0.id == id }) == true ? id : nil) {
                await station.readBuild(of: id)
            }
        }
    }
}

/// M12: plays only when the shown agent's own count rises, never on paging to another agent.
private struct BuildFailureFeedback: Equatable {
    let agent: AgentID
    let count: Int

    static func haptic(_ old: Self, _ new: Self) -> SensoryFeedback? {
        old.agent == new.agent && new.count > old.count ? PublicHaptics.failure : nil
    }
}

private struct BuildDrawerContent: View {
    let board: BuildBoard
    let root: PublicRoot
    @Binding var tab: BuildTab
    @Binding var expandRequested: Bool
    let onStep: (AgentID) -> Void
    @State private var picked: DiscSlot?
    @State private var statsFilled = false
    @Namespace private var morph
    @Environment(\.stationDrawerLandedLarge) private var full
    @Environment(\.stationSheetSurface) private var surface
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation

    private var id: AgentID { board.agent.id }
    private var isReading: Bool { station.inputs.agentReads.readingAgents.contains(id) }
    private var compact: Bool { full && tab != .overview }

    var body: some View {
        VStack(spacing: compact ? 12 : 16) {
            if compact {
                AgentDrawerStrip(
                    title: board.agent.name,
                    subtitle: [board.attributeName, board.agent.specialty?.rawValue,
                               "Lv \(board.agent.level) · M\(board.agent.mindscape)"].compactMap { $0 }.joined(separator: " · "),
                    portrait: board.agent.art, framing: AgentArtFraming(board.agent.face, role: .avatar),
                    pager: board.position.replacingOccurrences(of: " ", with: ""), showsSliver: board.roster.count > 1
                ) { star }
                .modifier(BuildGeometry(id: "hero", namespace: morph, reduceMotion: reduceMotion))
                .deckPager(enabled: board.roster.count > 1, page: page)
            } else {
                VStack(spacing: 16) {
                    hero
                        .modifier(BuildGeometry(id: "hero", namespace: morph, reduceMotion: reduceMotion))
                        .deckPager(enabled: board.roster.count > 1, page: page)
                    wells
                    if case let .failed(error) = loadState, !full {
                        errorCard(error)
                    } else {
                        engineRow
                        if !full {
                            halfGrade
                                .modifier(BuildGeometry(id: "grade", namespace: morph, reduceMotion: reduceMotion))
                        }
                    }
                }
                .frame(minHeight: full ? nil : minimumHero, alignment: .top)
                .fixedSize(horizontal: false, vertical: true)
                .stationHero()
                .animation(PublicMotion.headFade, value: loadState)
            }
            if full { deck }
        }
        .padding(.top, 22)
        .padding(.horizontal, 16)
        .fixedSize(horizontal: false, vertical: !full)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(PublicMotion.reducedToFade(PublicMotion.land, reduceMotion), value: full)
        .animation(PublicMotion.reducedToFade(PublicMotion.land, reduceMotion), value: tab)
        .sensoryFeedback(PublicHaptics.segment, trigger: tab)
        .sensoryFeedback(PublicHaptics.segment, trigger: id)
        .animation(PublicMotion.reducedToFade(PublicMotion.tabSnap, reduceMotion), value: id)
        .sensoryFeedback(trigger: failureFeedback, BuildFailureFeedback.haptic)
        .onChange(of: id) {
            picked = nil
            statsFilled = false
        }
        .onChange(of: full) { wasFull, isFull in
            if wasFull && !isFull {
                tab = .overview
                expandRequested = false
            }
        }
    }

    private var minimumHero: CGFloat {
        // Reserve the same half when an engine or a grade gives way to its state row.
        let height: CGFloat
        switch board.state {
        case .unbuilt, .ungraded: height = 512
        default: height = 494
        }
        return height - 22 - StationDrawerKind.heroPeekBottomPadding
    }

    private var failureFeedback: BuildFailureFeedback {
        BuildFailureFeedback(agent: id, count: station.inputs.agentReads.buildFailures[id]?.feedback ?? 0)
    }

    private var loadState: AgentsLoadState.Build {
        .init(grade: board.agent.grade, engine: board.build?.engine,
              error: station.inputs.agentReads.agentBuildErrors[id], reading: isReading)
    }

    private func errorCard(_ error: HoYoLABError) -> some View {
        BuildReadErrorCard(error: error, isReading: isReading,
                           retry: { Task { await station.retryBuilds(of: id) } },
                           present: { navigation.present($0, on: root) })
    }

    @ViewBuilder private var engineRow: some View {
        let signature = board.build != nil && board.engine == nil ? station.inputs.catalog.signatureWEngine(of: id) : nil
        if let engineID = board.engine?.id ?? signature?.id, let name = board.engine?.name ?? signature?.name {
            Button {
                navigation.present(.wEngine(id: engineID, name: name), on: root)
            } label: {
                BuildEngineRow(engine: board.engine, hasBuild: true, isReading: isReading, signature: signature)
            }
            .buttonStyle(AgentsPressStyle())
        } else {
            BuildEngineRow(engine: nil, hasBuild: board.build != nil, isReading: isReading)
        }
    }

    @ViewBuilder private var halfGrade: some View {
        switch board.state {
        case .unbuilt(let discs):
            BuildProgressLine(board: board, discs: discs, root: root)
        case .ungraded(let count):
            BuildUngradedLine(board: board, count: count, pick: inspect)
        case .graded(let report):
            HStack(spacing: 12) {
                Button { expandRequested = true } label: {
                    HStack(spacing: 10) {
                        Text(report.tier.rawValue).publicText(PublicTextStyle(22, .heavy, italic: true))
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 4) {
                                Text(BuildFormat.rolls(report.effectiveRolls)).publicText(AgentSheetStyle.tier(15))
                                Text("/ \(GradingFormat.oneDecimal(report.calibratedCeiling))").publicText(BuildStyle.small)
                                if let since = board.visibleChange {
                                    Text(BuildFormat.delta(since.delta))
                                        .publicText(BuildStyle.labelStrong, color: AgentSheetStyle.delta(since.delta))
                                }
                            }
                            BuildRollMeter(fraction: report.effectiveRolls / max(report.calibratedCeiling, 1))
                        }
                        Image(systemName: "chevron.up").publicText(BuildStyle.small)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(.rect)
                }
                .accessibilityHint("Expands build overview")
                if let weakest = board.weakest {
                    AgentSheetStyle.hairline.frame(width: 1, height: 28)
                    Button { inspect(weakest.slot) } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Weakest").publicText(BuildStyle.small)
                                Text("Slot \(weakest.slot.rawValue)").publicText(BuildStyle.labelStrong, color: PublicColor.amber)
                            }
                            Image(systemName: "chevron.right").publicText(BuildStyle.small)
                        }
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                    }
                    .accessibilityHint("Opens this Drive Disc and its rolls")
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .buttonStyle(AgentsPressStyle())
        case .kit, .noProfile:
            Button { expandRequested = true } label: { gradeLine.contentShape(.rect) }
                .buttonStyle(AgentsPressStyle())
                .accessibilityHint("Expands build overview")
        }
    }

    private func inspect(_ slot: DiscSlot) {
        picked = slot
        tab = .discs
        expandRequested = true
    }

    private var hero: some View {
        let agent = board.agent
        return heroArt
            .deckFace(id)
            .overlay(alignment: .top) {
                HStack(spacing: 0) {
                    DeckPageControls(subject: "agent", counter: board.position,
                                     canPage: { board.step($0) != nil }, page: page)
                    Spacer()
                    star
                }
                .padding(.horizontal, 4)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        if let rarity = agent.rarity {
                            PublicRankChip(rarity.rawValue, color: rarity == .s ? PublicColor.rankS : PublicColor.rankA)
                        }
                        if let faction = board.faction {
                            Text(faction.uppercased()).publicText(AgentSheetStyle.factionLabel)
                        }
                    }
                    StationDisplayHeading(agent.name, size: 46)
                    HStack(spacing: 5) {
                        if let attribute = board.attributeName {
                            OfficialIcon(agent.attribute, sub: agent.subAttribute, size: 15)
                            Text(attribute)
                        }
                        if let specialty = agent.specialty {
                            Text("·")
                            OfficialIcon(specialty, size: 15)
                            Text(specialty.rawValue)
                        }
                    }
                    .publicText(AgentSheetStyle.identity)
                    .lineLimit(1)
                }
                .padding(16)
                .deckFace(id)
            }
            .clipShape(.rect(cornerRadius: 12))
            .drawerFrame()
            .frame(height: 244)
    }

    private var heroArt: some View {
        let agent = board.agent
        let reference = CGRect(x: 96, y: -10, width: 300, height: 414)
        let center = UnitPoint(x: 0.70, y: 0.36)
        return GeometryReader { geometry in
            let reach = hypot(geometry.size.width * center.x, geometry.size.height * (1 - center.y))
            ZStack(alignment: .topLeading) {
                RadialGradient(stops: [.init(color: Color(rgba: 0x3A352AFF), location: 0),
                                       .init(color: Color(rgba: 0x151517FF), location: 0.58),
                                       .init(color: PublicColor.crtInk, location: 1)],
                               center: center, startRadius: 0, endRadius: reach)
                    .opacity(surface == .glass ? 0.68 : 1)
                if let face = agent.face, let framing = AgentsOnDeckArtFraming(face: face, reference: reference) {
                    PublicFramedImage(agent.art, framing: framing.cacheName) { framing.place(image: $0, frame: $1) } placeholder: {
                        EmptyView()
                    }
                } else {
                    PublicRemoteImage(agent.art, focus: .top)
                        .frame(width: reference.width, height: reference.height)
                        .offset(x: reference.minX, y: reference.minY)
                }
                LinearGradient(colors: [PublicColor.crtInk.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 52)
                LinearGradient(stops: [.init(color: PublicColor.crtInk.opacity(0.85), location: 0),
                                       .init(color: PublicColor.crtInk.opacity(0.65), location: 0.60),
                                       .init(color: PublicColor.crtInk.opacity(0), location: 1)],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: 200)
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .clipped()
        }
        .crtGlass(radius: 12, depth: .hero)
        .accessibilityHidden(true)
    }

    private var star: some View {
        Button {
            Task { await station.setStarred(!board.agent.isStarred, agent: id) }
        } label: {
            Image(systemName: board.agent.isStarred ? "star.fill" : "star")
                .fixedPublicFont(.text(compact ? 13 : 15, .medium))
                .foregroundStyle(board.agent.isStarred ? PublicColor.amber : PublicColor.text)
                .id(id)
                .symbolEffect(.bounce, options: .nonRepeating, value: !reduceMotion && board.agent.isStarred)
                .frame(width: compact ? 30 : 34, height: compact ? 30 : 34)
                .stationInteractiveGlass(in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(AgentsPressStyle())
        .disabled(board.agent.level == 0)
        .accessibilityLabel(board.agent.isStarred ? "Unstar agent" : "Star agent")
    }

    private func page(_ step: Int) {
        if let next = board.step(step) { onStep(next) }
    }

    private var wells: some View {
        let agent = board.agent
        let core = board.build?.skills[.core]
        return HStack(spacing: 8) {
            AgentDrawerWell(title: "Level") {
                PublicFigure(agent.level > 0 ? "\(agent.level)" : "–", unit: agent.level > 0 ? "/60" : "",
                             style: AgentSheetStyle.tier(22), unitStyle: BuildStyle.label)
            }
            AgentDrawerWell(title: "Mindscape", value: "M\(agent.mindscape)") {
                BuildCells(lit: agent.mindscape, of: 6, height: 10)
            }
            AgentDrawerWell(title: "Core skill", value: core.map { BuildFormat.core($0) } ?? "–") {
                BuildCells(lit: max(0, (core ?? 1) - 1), of: 6, height: 10, color: PublicColor.liveGreen)
            }
        }
        .frame(height: 64)
    }

    private var gradeLine: some View {
        HStack(spacing: 10) {
            if case .kit = board.state {
                Text("Suggested build").publicText(BuildStyle.labelStrong)
                if let set = board.suggested?.fourPiece {
                    gradeDivider
                    Text("4pc \(set)").publicText(BuildStyle.small)
                }
                if let role = board.roleClass { Text("· \(role.displayName)").publicText(BuildStyle.small) }
            } else {
                Text("Ungraded").publicText(BuildStyle.labelStrong)
                Text("\(board.slots.count) of 6 discs").publicText(BuildStyle.small)
                gradeDivider
                Text("No grading profile yet").publicText(BuildStyle.small)
            }
            Spacer(minLength: 0)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .padding(.top, 10)
        .frame(height: 36)
        .overlay(alignment: .top) { AgentSheetStyle.hairline.frame(height: 1) }
        .accessibilityElement(children: .combine)
    }

    private var gradeDivider: some View {
        AgentSheetStyle.hairline.frame(width: 1, height: 13)
    }

    private var deck: some View {
        ZStack(alignment: .bottom) {
            HStack(spacing: 6) {
                ForEach(BuildTab.allCases, id: \.self) { item in
                    let readout = board.readout(item)
                    AgentDrawerTab(title: item.rawValue, readout: readout.text, accent: readout.accent, selected: item == tab) {
                        tab = item
                    }
                }
            }
            .padding(.horizontal, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if case let .failed(error) = loadState { errorCard(error) }
                    switch tab {
                    case .overview:
                        BuildOverview(board: board, region: station.inputs.region, morph: morph,
                                      onHistory: { navigation.present(.buildHistory(id), on: root) },
                                      onWeakest: inspect)
                    case .discs:
                        BuildDiscs(board: board, root: root, picked: $picked)
                    case .stats:
                        BuildStats(board: board, filled: $statsFilled, isReading: isReading)
                    case .kit:
                        BuildKit(board: board)
                    }
                    actions
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .deckFace(tab)
            .clipShape(.rect(cornerRadius: 28))
            .publicSurface(AgentSheetStyle.frontSlab)
            .padding(.bottom, 48)
            .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { drag in
                guard let step = DeckSwipe.step(drag.translation, predicted: drag.predictedEndTranslation),
                      let index = BuildTab.allCases.firstIndex(of: tab) else { return }
                let next = index + step
                if BuildTab.allCases.indices.contains(next) { tab = BuildTab.allCases[next] }
            })
        }
        .transition(.opacity)
    }

    private var actions: some View {
        HStack(spacing: 8) {
            action("History", icon: "clock.arrow.circlepath", route: .buildHistory(id), enabled: board.build != nil)
            action("Share", icon: "square.and.arrow.up", route: .shareBuild(id), enabled: board.build != nil)
            action("Compare", icon: "rectangle.on.rectangle", route: .compare([id]), enabled: true)
        }
    }

    private func action(_ title: String, icon: String, route: PublicSheetRoute, enabled: Bool) -> some View {
        Button {
            navigation.present(route, on: root)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: icon).fixedPublicFont(.symbol(14, .medium))
                    .accessibilityHidden(true)
                Text(title).publicText(PublicTextStyle(14, .semibold, color: AgentSheetStyle.actionInk))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 44)
            .publicSurface(AgentSheetStyle.actionKey)
            .contentShape(.rect)
        }
        .buttonStyle(AgentsPressStyle())
        .opacity(enabled ? 1 : 0.4)
        .disabled(!enabled)
    }
}

struct BuildGeometry: ViewModifier {
    let id: String
    let namespace: Namespace.ID
    let reduceMotion: Bool

    func body(content: Content) -> some View {
        if reduceMotion { content.transition(.opacity) }
        else { content.matchedGeometryEffect(id: id, in: namespace).transition(.opacity) }
    }
}

struct BuildCells: View {
    let lit: Int
    let of: Int
    var height: CGFloat = 8
    var color = PublicColor.lampGreen
    var unlit = BuildStyle.skillUnlit
    var spacing: CGFloat = 4
    @Environment(\.stationSheetSurface) private var sheetSurface

    var body: some View {
        let off = sheetSurface == .glass ? PublicColor.glassCellUnlit : unlit
        HStack(spacing: spacing) {
            ForEach(0..<max(of, 0), id: \.self) { index in
                RoundedRectangle(cornerRadius: PublicRadius.indicator).fill(index < lit ? color : off).frame(maxWidth: .infinity)
            }
        }
        .frame(height: height)
        .accessibilityLabel("\(lit) of \(of)")
    }
}

struct BuildEngineRow: View {
    let engine: BuildBoard.Engine?
    let hasBuild: Bool
    var isReading = false
    var signature: CatalogWEngine?

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let engine {
                    PublicRemoteImage(engine.art, fit: true)
                } else {
                    Image(systemName: "plus")
                        .fixedPublicFont(.symbol(18))
                        .foregroundStyle(PublicColor.faint)
                }
            }
            .frame(width: 48, height: 48)
            .publicSurface(AgentSheetStyle.lcd(24))
            .clipShape(.circle)
            VStack(alignment: .leading, spacing: 3) {
                Text(engine?.name ?? "No W-Engine")
                    .publicText(PublicTextStyle(17, .semibold, color: engine == nil ? PublicColor.detail : PublicColor.text))
                    .lineLimit(1)
                if let engine {
                    HStack(spacing: 8) {
                        Text("Lv \(engine.level) · R\(engine.refinement)").publicText(BuildStyle.body)
                        if engine.isSignature { Text("Signature").publicText(PublicTextStyle(13, .semibold, color: PublicColor.amber)) }
                        BuildCells(lit: engine.refinement, of: 5, height: 8, color: PublicColor.amber, spacing: 3).frame(width: 52)
                    }
                } else {
                    Text(isReading ? "Reading build…" : hasBuild ? "Equip one in game, then refresh" : "Not read yet")
                        .publicText(BuildStyle.label)
                }
            }
            Spacer(minLength: 4)
            if let signature {
                VStack(spacing: 2) {
                    PublicRemoteImage(signature.icon, fit: true).frame(width: 30, height: 30).opacity(0.5)
                    Text("SIG").fixedPublicFont(.lcd(8)).tracking(0.8).foregroundStyle(PublicColor.amber)
                }
            }
            if engine != nil || signature != nil {
                Image(systemName: "chevron.right")
                    .fixedPublicFont(.text(13, .semibold))
                    .foregroundStyle(PublicColor.muted)
            }
        }
        .padding(.trailing, 4)
        .frame(height: 52)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

enum BuildStyle {

    static let label = PublicTextStyle(13, color: PublicColor.muted)
    static let labelStrong = PublicTextStyle(13, .medium, color: PublicColor.muted)
    static let body = PublicTextStyle(13, color: PublicColor.detail)
    static let title = PublicTextStyle(16, .semibold)
    static let rowTitle = PublicTextStyle(15, .semibold)
    static let small = PublicTextStyle(12, color: PublicColor.muted)
    static let dockFigure = PublicTextStyle(15, .bold, expanded: true, tabular: true, maxScale: 1.3)
    static let breakpointFigure = PublicTextStyle(17, .bold, expanded: true, tabular: true, maxScale: 1.3)
    static let sectionTitle = PublicTextStyle(21, .bold, tracking: -0.015)
    static let slotName = PublicTextStyle(13, color: PublicColor.muted, maxScale: 1.3)
    static let statName = PublicTextStyle(13, color: PublicColor.detail, maxScale: 1.3)
    static let empty = PublicTextStyle(15, .semibold, color: PublicColor.muted)

    static let card = PublicSurface.slab(shape: .continuous(22))
    static let hairline = Color(rgba: 0xFFFFFF12)
    static let barGround = PublicColor.lampOff
    static let skillUnlit = Color(hex: 0x23262B)
    static let meterUnlit = Color(hex: 0x2A2E34)
    static let short = [Color(hex: 0xC98A00), PublicColor.amber]
    static let reached = [Color(hex: 0x26A641), PublicColor.up]
}

struct BuildSectionHeader: View {
    let title: String
    var trailing: String?
    var trailingColor: Color?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).publicText(BuildStyle.sectionTitle).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let trailing { Text(trailing).publicText(BuildStyle.label, color: trailingColor) }
        }
        .padding(.horizontal, 2)
        .padding(.top, 12)
    }
}
