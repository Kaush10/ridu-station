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
    @State private var enteringEdge: Edge = .trailing
    @State private var picked: DiscSlot?
    @State private var detail: BuildDetail?
    @Namespace private var morph
    @Environment(\.stationDrawerLandedLarge) private var full
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation

    private var id: AgentID { board.agent.id }
    private var isReading: Bool { station.inputs.agentReads.readingAgents.contains(id) }
    private var compact: Bool { full && tab != .overview }

    var body: some View {
        VStack(spacing: 12) {
            VStack(spacing: full ? 10 : 14) {
                BuildAgentPager(board: board, compact: compact, full: full, onStep: onStep) {
                    star
                    if board.build != nil { menu }
                }
                if !compact {
                    wells
                    if case let .failed(error) = loadState, !full {
                        errorCard(error)
                    } else {
                        engineRow.id(id).transition(.opacity)
                        if !full {
                            halfGrade
                                .modifier(BuildGeometry(id: "grade", namespace: morph, reduceMotion: reduceMotion))
                        }
                    }
                }
            }
            .frame(minHeight: full ? nil : minimumHero, alignment: .top)
            .fixedSize(horizontal: false, vertical: true)
            .stationHero()
            .animation(PublicMotion.headFade, value: loadState)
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
        .onChange(of: id) { picked = nil }
        .sheet(item: $detail) { item in
            switch item {
            case .engine(let engineID, let name):
                WEngineInspectSheet(engineID: engineID, engineName: name, root: root, onWearer: showWearer)
            case .set(let setID, let name):
                DriveDiscInspectSheet(discID: setID, discName: name, root: root, onWearer: showWearer)
            case .history: BuildHistorySheet(agent: id)
            case .share: ShareSheet(agent: id)
            case .mindscape: BuildMindscapeSheet(board: board)
            }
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
                detail = .engine(engineID, name)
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
            BuildProgressLine(board: board, discs: discs, inspectSet: inspectSet)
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
        select(.discs)
        expandRequested = true
    }

    private enum BuildDetail: Hashable, Identifiable {
        case engine(Int, String), set(Int, String), history, share, mindscape
        var id: Self { self }
    }

    private func showWearer(_ wearer: AgentID) {
        detail = nil
        if wearer != id { onStep(wearer) }
    }

    private func inspectSet(_ set: BuildBoard.SetCount) {
        detail = .set(set.id, set.name)
    }

    private var menu: some View {
        Menu {
            Button("Build History", systemImage: "clock.arrow.circlepath") { detail = .history }
            Button("Share Build", systemImage: "square.and.arrow.up") { detail = .share }
        } label: {
            Image(systemName: "ellipsis")
                .fixedPublicFont(.symbol(16, .bold))
                .frame(width: 34, height: 34)
                .stationInteractiveGlass(in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .tint(PublicColor.text)
        .accessibilityLabel("Build actions")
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
                .frame(width: 34, height: 34)
                .stationInteractiveGlass(in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(AgentsPressStyle())
        .disabled(board.agent.level == 0)
        .accessibilityLabel(board.agent.isStarred ? "Unstar agent" : "Star agent")
    }

    private var wells: some View {
        let agent = board.agent
        let core = board.build?.skills[.core]
        return HStack(spacing: 8) {
            AgentDrawerWell(title: "Level") {
                PublicFigure(agent.level > 0 ? "\(agent.level)" : "–", unit: agent.level > 0 ? "/60" : "",
                             style: AgentSheetStyle.tier(22), unitStyle: BuildStyle.label)
            }
            Button { select(.kit) } label: {
                AgentDrawerWell(title: "Core skill", value: core.map { BuildFormat.core($0) } ?? "–") {
                    BuildCells(lit: max(0, (core ?? 1) - 1), of: 6, height: 10, color: PublicColor.liveGreen)
                }
            }
            .buttonStyle(AgentsPressStyle())
            .accessibilityHint("Shows skills and passives")
            Button { detail = .mindscape } label: {
                AgentDrawerWell(title: "Mindscape", value: "M\(agent.mindscape)") {
                    BuildCells(lit: agent.mindscape, of: 6, height: 10)
                }
            }
            .buttonStyle(AgentsPressStyle())
            .accessibilityHint("Shows Mindscape Cinema")
        }
        .frame(height: full ? 56 : 64)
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

    private func select(_ item: BuildTab) {
        guard item != tab else { return }
        enteringEdge = BuildTab.allCases.prefix(while: { $0 != item }).contains(tab) ? .trailing : .leading
        tab = item
    }

    /// Fade out the previous text before bringing the next page into focus.
    private var pageTransition: AnyTransition {
        let arrival = reduceMotion ? AnyTransition.opacity
            : .opacity.combined(with: .offset(x: enteringEdge == .trailing ? 18 : -18))
        return .asymmetric(insertion: arrival.animation(PublicMotion.todayScreenIn.delay(0.07)),
                           removal: .opacity.animation(PublicMotion.wellPageOut))
    }

    private var deck: some View {
        VStack(spacing: 10) {
            ZStack(alignment: .top) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if case let .failed(error) = loadState { errorCard(error) }
                        switch tab {
                        case .overview:
                            BuildOverview(board: board, region: station.inputs.region, morph: morph,
                                          onHistory: { detail = .history }, onStats: { select(.stats) },
                                          onWeakest: inspect)
                        case .discs:
                            BuildDiscs(board: board, inspectSet: inspectSet, picked: $picked)
                        case .stats:
                            BuildStats(board: board, isReading: isReading)
                        case .kit:
                            BuildKit(board: board) { detail = .mindscape }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.hidden)
                .id(tab)
                .transition(pageTransition)
            }
            .id(id)
            .transition(.opacity)
            .clipShape(.rect(cornerRadius: 28))
            .publicSurface(AgentSheetStyle.frontSlab)
            .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { drag in
                guard let step = DeckSwipe.step(drag.translation, predicted: drag.predictedEndTranslation),
                      let index = BuildTab.allCases.firstIndex(of: tab) else { return }
                let next = index + step
                if BuildTab.allCases.indices.contains(next) { select(BuildTab.allCases[next]) }
            })
            DrawerTabs(items: BuildTab.allCases, selection: tab, title: { $0.rawValue.capitalized }, symbol: { item in
                switch item {
                case .overview: "rectangle.grid.2x2.fill"
                case .discs: "opticaldisc"
                case .stats: "chart.bar.fill"
                case .kit: "bolt.fill"
                }
            }, detail: { board.readout($0).line }, identifier: "build", select: select)
                .padding(.bottom, 4)
        }
        .transition(.opacity)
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
    static let sectionTitle = PublicTextStyle(21, .bold, tracking: -0.015)
    static let slotName = PublicTextStyle(13, color: PublicColor.muted, maxScale: 1.3)
    static let empty = PublicTextStyle(15, .semibold, color: PublicColor.muted)

    static let card = PublicSurface.slab(shape: .continuous(22))
    static let hairline = Color(rgba: 0xFFFFFF12)
    static let skillUnlit = Color(hex: 0x23262B)
    static let meterUnlit = Color(hex: 0x2A2E34)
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
