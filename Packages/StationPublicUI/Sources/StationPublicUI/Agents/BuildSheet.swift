import StationCore
import StationDesignKit
import SwiftUI

struct BuildSheet: View {
    @State var agent: AgentID
    @State var browse: AgentsBrowse?
    let root: PublicRoot
    @State var tab: BuildTab
    let onPage: (AgentID) -> Void
    @State private var expandRequested = false

    // Reserve one two-line status row for every build, including while a new agent loads.
    private static let heroHeight: CGFloat = 22 + 244 + 64 + 52 + 56 + 3 * 16
    @Environment(PublicStation.self) private var station

    var body: some View {
        if let board = BuildBoard(station.inputs, agent: agent, order: browse?.order(on: station.inputs.uid) ?? []) {
            let prefersFull = tab != .overview || expandRequested || AgentDrawerFixture.fullBuild
            StationDrawer(.heroPeek, layout: .plain, prefersFull: prefersFull, heroHeight: Self.heroHeight) {
                BuildDrawerContent(board: board, root: root, tab: $tab, expandRequested: $expandRequested,
                                   onStep: show)
            }
            .task(id: station.inputs.roster?.agents?.value.contains(where: { $0.id == agent }) == true ? agent : nil) {
                await station.readBuild(of: board.agent.id)
            }
        } else {
            StationDrawer(.workspace) {
                if station.inputs.readingRoster {
                    AgentReadingRow(label: "Reading agent")
                } else {
                    Text("Agent unavailable.").publicText(BuildStyle.body)
                }
            }
        }
    }

    private func show(_ next: AgentID) {
        browse = browse?.following(next)
        agent = next
        onPage(next)
    }
}

private extension BuildTab {
    var symbol: String {
        switch self {
        case .overview: "person.crop.rectangle"
        case .discs: "opticaldisc"
        case .stats: "chart.bar.fill"
        case .kit: "bolt.square"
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
    @State private var detail: BuildDetail?
    @Namespace private var morph
    @Environment(\.stationDrawerLandedLarge) private var full
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation

    private var id: AgentID { board.agent.id }
    private var isReading: Bool { station.inputs.readingBuild(id) }
    private var awaitingBuild: Bool { board.build == nil && loadState == .reading }

    var body: some View {
        Group {
            if full {
                DrawerPager(items: BuildTab.allCases, selection: $tab, title: { $0.rawValue.capitalized },
                            symbol: { $0.symbol }, detail: board.readout, identifier: "build",
                            height: { $0.screenHeight(available: $1) }, screen: screen, page: page)
                    .padding(.top, 22)
                    .background {
                        BuildDrawerGround(tint: Attribute.tint(board.agent.attribute, sub: board.agent.subAttribute))
                    }
            } else {
                ScrollView {
                    VStack(spacing: 16) {
                        screen(244)
                        wells
                        if awaitingBuild {
                            AgentReadingRow(label: "Reading \(board.agent.name)’s build")
                            PublicLoadingLine(height: 36)
                        } else if case let .failed(error) = loadState {
                            errorCard(error)
                        } else {
                            engineRow
                            halfGrade
                                .modifier(BuildGeometry(id: "grade", namespace: morph, reduceMotion: reduceMotion))
                        }
                    }
                    .animation(PublicMotion.headFade, value: loadState)
                    .padding(.horizontal, PublicMetric.gutter)
                    .padding(.top, 22)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .animation(PublicMotion.reducedToFade(PublicMotion.land, reduceMotion), value: full)
        .sensoryFeedback(PublicHaptics.segment, trigger: tab) { _, next in full || next != .overview }
        .sensoryFeedback(PublicHaptics.selection, trigger: detail) { _, next in next != nil }
        .sensoryFeedback(PublicHaptics.segment, trigger: id)
        .sensoryFeedback(trigger: failureFeedback, BuildFailureFeedback.haptic)
        .onChange(of: id) { picked = nil }
        .sheet(item: $detail) { item in
            switch item {
            case .engine(let engineID, let name):
                WEngineInspectSheet(engineID: engineID, engineName: name, root: root, wearer: id, onWearer: showWearer)
            case .set(let setID, let name):
                DriveDiscInspectSheet(discID: setID, discName: name, root: root, onWearer: showWearer)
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
                BuildEngineRow(engine: board.engine, hasBuild: true, signature: signature)
            }
            .buttonStyle(AgentsPressStyle())
        } else {
            BuildEngineRow(engine: nil, hasBuild: board.build != nil)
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
                .buttonStyle(AgentsPressStyle(haptic: PublicHaptics.selection))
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
                .buttonStyle(AgentsPressStyle(haptic: PublicHaptics.selection))
                .accessibilityHint("Expands build overview")
        }
    }

    private func inspect(_ slot: DiscSlot) {
        picked = slot
        tab = .discs
        expandRequested = true
    }

    private enum BuildDetail: Hashable, Identifiable {
        case engine(Int, String), set(Int, String), share, mindscape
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
        AgentStarKey(agent: id, name: board.agent.name, starred: board.agent.isStarred)
            .disabled(board.agent.level == 0)
    }

    private var wells: some View {
        let agent = board.agent
        let core = board.build?.skills[.core]
        return HStack(spacing: 8) {
            AgentDrawerWell(title: "Level") {
                PublicFigure(agent.level > 0 ? "\(agent.level)" : "–", unit: agent.level > 0 ? "/60" : "",
                             style: AgentSheetStyle.tier(22), unitStyle: BuildStyle.label)
            }
            Button { tab = .kit } label: {
                AgentDrawerWell(title: "Core skill", value: awaitingBuild ? nil : core.map { BuildFormat.core($0) } ?? "–") {
                    if awaitingBuild {
                        PublicLoadingLine(height: 10)
                    } else {
                        BuildCells(lit: max(0, (core ?? 1) - 1), of: 6, height: 10, color: PublicColor.liveGreen)
                    }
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

    private func screen(_ height: CGFloat) -> some View {
        BuildAgentPager(board: board, height: height, onStep: onStep) {
            star
            if board.build != nil { menu }
        }
    }

    private func page(_ item: BuildTab, height: CGFloat) -> some View {
        VStack(spacing: 12) {
            if item == .overview {
                wells
                if awaitingBuild {
                    PublicLoadingLine(height: 52)
                } else {
                    engineRow
                }
            }
            Group {
                if item == .kit {
                    BuildKit(board: board) { detail = .mindscape }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                } else {
                    let available = height - (item == .overview ? 140 : 0)
                    ScrollView {
                        VStack(alignment: .leading, spacing: item == .overview ? overviewSpacing(available) : 10) {
                            if case let .failed(error) = loadState { errorCard(error) }
                            if awaitingBuild {
                                AgentReadingRow(label: "Reading \(board.agent.name)’s build")
                                PublicLoadingLine(height: 36)
                                PublicLoadingLine(height: 36)
                            } else {
                                panel(item, height: available)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .padding(.horizontal, 16)
                        .padding(.top, 14)
                        .padding(.bottom, 16)
                    }
                    .scrollIndicators(.hidden)
                    .scrollBounceBehavior(.basedOnSize)
                    .clipShape(.rect(cornerRadius: 28))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background { PublicMorphSurface(AgentSheetStyle.frontSlab) }
        }
    }

    private func overviewSpacing(_ height: CGFloat) -> CGFloat {
        guard board.report != nil, board.dock == nil else { return 10 }
        return min(24, 10 + max(0, height - 320) / 6)
    }

    @ViewBuilder private func panel(_ item: BuildTab, height: CGFloat) -> some View {
        switch item {
        case .overview:
            BuildOverview(board: board, region: station.inputs.region, morph: morph,
                          onStats: { tab = .stats }, onWeakest: inspect)
        case .stats:
            BuildStats(board: board, available: height - 30).id(id)
        case .discs:
            BuildDiscs(board: board, available: height - 30, inspectSet: inspectSet, picked: $picked) { engine in
                detail = .engine(engine.id, engine.name)
            }
        case .kit: EmptyView()
        }
    }
}

extension BuildTab {
    func screenHeight(available: CGFloat) -> CGFloat {
        switch self {
        case .overview, .stats: min(216, max(112, available - 464))
        case .discs: min(148, max(104, available - 552))
        case .kit: min(112, max(100, available - 580))
        }
    }
}

private struct BuildDrawerGround: View {
    let tint: Color

    var body: some View {
        RadialGradient(colors: [tint.opacity(0.055), .clear], center: .topTrailing,
                       startRadius: 0, endRadius: 390)
            .overlay {
                Canvas { context, size in
                    var lines = Path()
                    for y in stride(from: 0.0, to: size.height, by: 2) {
                        lines.addRect(CGRect(x: 0, y: y, width: size.width, height: 0.5))
                    }
                    context.fill(lines, with: .color(PublicColor.white.opacity(0.024)))
                }
            }
            .allowsHitTesting(false)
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
                    Text(hasBuild ? "Equip in game, then refresh" : "Not read yet")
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
