import StationCore
import StationDesignKit
import SwiftUI

struct BossDossierSheet: View {
    let bossName: String
    let cycleId: String?
    let requestedTab: BossDossierTab
    let root: PublicRoot
    @State private var pagedName: String?
    @State private var tab: BossDossierTab
    @State private var expandRequested: Bool
    @State private var phaseIndex = 0
    @State private var tabChanges = 0
    @State private var scroll = ScrollPosition(edge: .top)
    @State private var read = CodexRead()
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @Environment(\.publicLinkScheme) private var linkScheme

    init(bossName: String, cycleId: String? = nil, initialTab: BossDossierTab = .thisCycle, root: PublicRoot) {
        self.bossName = bossName
        self.cycleId = cycleId
        self.requestedTab = initialTab
        self.root = root
        self._tab = State(initialValue: initialTab)
        self._expandRequested = State(initialValue: initialTab != .thisCycle)
    }

    var body: some View {
        let inputs = station.inputs
        let name = pagedName ?? bossName
        let board = BossDossierBoard(inputs, bossName: name, cycleId: cycleId)
        let format = EndgameFormat(region: inputs.region)

        let readingRuns = board.runs.isEmpty && inputs.account.isLinked && inputs.isReading
        let fill = (tab == .thisCycle && board.cycleState == .outsideRotation)
            || (tab == .yourRuns && board.runs.isEmpty && !readingRuns)
        ScrollViewReader { reader in
            StationDrawer(.heroPeek, layout: fill ? .scrollFilling : .scroll, spacing: 12,
                          prefersFull: expandRequested || CodexDrawerFixture.opensFull, footerStyle: .inset) {
                VStack(alignment: .leading, spacing: 12) {
                    CodexSavedStatus(offline: inputs.isOffline || inputs.companion.isOffline,
                                     date: board.offlineSavedAt, region: inputs.region)
                    BossDossierFront(board: board, tab: tab, phaseIndex: phaseIndex, expandRequested: $expandRequested,
                                     onPage: { page(board, direction: $0) }) { destination in
                        if destination == .bossIntel { phaseIndex = 0 }
                        if destination == tab { tabChanges += 1 }
                        else { select(destination) }
                        expandRequested = true
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .stationHero()

                BossDossierPanels(tab: tab, select: select) {
                    switch tab {
                    case .thisCycle:
                        BossCyclePanel(board: board) { selectFromKey(.bossIntel) }
                    case .bossIntel:
                        BossIntelPanel(board: board, phaseIndex: $phaseIndex, loading: read.loading,
                                       offline: inputs.isOffline || inputs.companion.isOffline) {
                            read.retry()
                        }
                    case .yourRuns:
                        if readingRuns {
                            CodexLoadingStatus(subject: "saved runs")
                        } else {
                            BossRunsPanel(board: board, format: format, presentBuild: { navigation.presentBuild(of: $0, on: root) },
                                          openCycle: openCycle, select: selectFromKey)
                        }
                    }
                }
            } footer: {
                BossDossierTabs(board: board, tab: tab, now: inputs.now, readingRuns: readingRuns, select: select)
            }
            .scrollPosition($scroll)
            .onChange(of: tab) {
                if scroll.isPositionedByUser { scroll.scrollTo(edge: .top) }
            }
            .task(id: board.intel != nil) {
                if CodexDrawerFixture.matches("06.4b"), board.intel != nil {
                    await Task.yield()
                    reader.scrollTo("boss.stun", anchor: .top)
                }
            }
        }
        .sensoryFeedback(PublicHaptics.segment, trigger: tabChanges)
        .sensoryFeedback(PublicHaptics.segment, trigger: name)
        .codexRead($read, resource: name, offline: inputs.isOffline) {
            guard !name.contains("???") else { return true }
            await station.loadBossIntel(named: name)
            return station.inputs.companion.bossIntel(named: name) != nil
        }
        .task {
            if station.inputs.companion.currentAssaultBrief == nil { await station.loadAssaultBriefs() }
        }
        .onChange(of: requestedTab) { _, next in
            if next != .thisCycle { expandRequested = true }
            withAnimation(PublicMotion.reducedToFade(PublicMotion.deckMorph, reduceMotion)) { tab = next }
        }
    }

    private func select(_ next: BossDossierTab) {
        guard next != tab else { return }
        tabChanges += 1
        selectFromKey(next)
    }

    // Empty-state metal keys already give feedback on press.
    private func selectFromKey(_ next: BossDossierTab) {
        withAnimation(PublicMotion.reducedToFade(PublicMotion.deckMorph, reduceMotion)) { tab = next }
        navigation.present(.bossDossier(bossName: bossName, cycleId: cycleId, tab: next), on: root)
    }

    private func page(_ board: BossDossierBoard, direction: Int) {
        guard let next = board.neighbour(direction) else { return }
        withAnimation(PublicMotion.reducedToFade(PublicMotion.deckMorph, reduceMotion)) {
            pagedName = next
            phaseIndex = 0
        }
    }

    private func openCycle(_ id: Int) {
        let destination = PublicSheetRoute.cycle(EndgameCycleRef(.assault, id))
        if root == .endgame {
            navigation.present(destination, on: root)
        } else {
            navigation.present(nil as CodexSheetRoute?, on: root)
            openURL(PublicLink(root: .endgame, sheet: destination).url(scheme: linkScheme))
        }
    }
}

private struct BossDossierFront: View {
    let board: BossDossierBoard
    let tab: BossDossierTab
    let phaseIndex: Int
    @Binding var expandRequested: Bool
    let onPage: (Int) -> Void
    let expand: (BossDossierTab) -> Void
    @Environment(\.stationDrawerLandedLarge) private var large
    @Environment(\.stationSheetSurface) private var surface

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let radius: CGFloat = 28
    private var canPage: Bool { board.cycleBossNames.count > 1 && board.cycleIndex != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            crt
            if !large, let stage = board.stageBrief { halfCycle(stage) }
        }
        .animation(PublicMotion.reducedToFade(PublicMotion.land, reduceMotion), value: large)
        .onChange(of: large) { _, isFull in
            if !isFull { expandRequested = false }
        }
    }

    private func halfCycle(_ stage: DeadlyAssaultStageBrief) -> some View {
        Button {
            expand(.thisCycle)
        } label: {
            VStack(alignment: .leading, spacing: 9) {
                EndgameHairline()
                BossCycleReadout(board: board)
                HStack(spacing: 12) {
                    if case .triggerAndPayoff = stage.stageMechanic.summary {
                        CodexProse(paragraphs: stage.stageMechanic.paragraphs, style: PublicTextStyle(15))
                    } else if let headline = stage.stageHeadline {
                        Text(headline).publicText(PublicTextStyle(15)).lineSpacing(3)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up").publicText(CodexStyle.detail)
                }
                .lineLimit(3)
                .multilineTextAlignment(.leading)
            }
            .frame(minHeight: 106, alignment: .top)
            .contentShape(.rect)
        }
        .buttonStyle(AgentsPressStyle())
        .accessibilityHint("Shows the full stage mechanic and scoring rules")
        .deckFace(board.bossName)
        .deckPager(enabled: canPage, page: onPage)
    }

    private var crt: some View {
        ZStack(alignment: .bottomLeading) {
            PublicColor.sidebarChamber.opacity(surface == .glass ? 0.65 : 1)
            ZStack(alignment: .bottomLeading) {
                let framing = DrawerArtFraming.boss
                PublicFramedImage(board.art, framing: framing.cacheName,
                                  fade: PublicEdgeFade(top: 0.06, sides: 0.12, bottomFrom: 0.82), place: framing.place) {
                    Text(EndgameArt.initials(of: board.bossName))
                        .publicText(PublicTextStyle(100, .black, expanded: true, tracking: -0.02, color: PublicColor.machined))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(.top, 36)
                        .padding(.trailing, 18)
                }
                .accessibilityHidden(true)
                LinearGradient(stops: [.init(color: PublicColor.sidebarChamber.opacity(0.86), location: 0),
                                       .init(color: PublicColor.sidebarChamber.opacity(0.55), location: 0.45),
                                       .init(color: .clear, location: 0.85)],
                               startPoint: .leading, endPoint: .trailing)
                LinearGradient(colors: [.clear, PublicColor.sidebarChamber.opacity(0.76)],
                               startPoint: .center, endPoint: .bottom)
                GeometryReader { box in
                    identity
                        .frame(width: box.size.width * 0.64, alignment: .leading)
                        .frame(maxHeight: .infinity, alignment: .bottomLeading)
                        .padding(.leading, 18)
                        .padding(.top, 48)
                        .padding(.bottom, 16)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .deckFace(board.bossName)
            .accessibilityElement(children: .contain)
            .accessibilityValue(board.cycleIndex.map { "\($0 + 1) of \(board.cycleBossNames.count)" } ?? "")
            .deckPager(enabled: canPage, page: onPage)
            Color.clear.crtGlass(radius: radius, depth: .hero).allowsHitTesting(false)
        }
        .frame(height: 248)
        .clipShape(.rect(cornerRadius: radius))
        .overlay(alignment: .top) {
            HStack {
                if board.cycleIndex == nil {
                    Text("CATALOG").publicText(CodexSheetStyle.kicker, color: PublicColor.onAirPhosphor)
                        .padding(.horizontal, 14)
                        .frame(height: 44)
                }
                Spacer(minLength: 0)
                if board.art == nil { Text("NO ART ON FILE").publicText(CodexSheetStyle.kicker, color: PublicColor.faint) }
            }
            .padding(.leading, 4)
            .padding(.trailing, 18)
            .padding(.top, 4)
        }
    }

    private var identity: some View {
        VStack(alignment: .leading, spacing: 0) {
            let tags = [board.intel?.tier, board.intel?.type, board.intel?.faction].compactMap { $0 }
            if !tags.isEmpty {
                Text(tags.joined(separator: " · ").uppercased())
                    .publicText(CodexSheetStyle.kicker, color: PublicColor.figureDim)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .frame(maxWidth: 244, alignment: .leading)
                    .padding(.bottom, 8)
            }
            title.publicGlow(.black.opacity(0.8), radius: 5, y: 1)
            let values = board.resistanceRows(phaseIndex: large && tab == .bossIntel ? phaseIndex : 0).filter { $0.percent != 0 }
            if !values.isEmpty {
                let signals = PublicFlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(values) { value in
                        let tint = value.percent < 0 ? PublicColor.up : PublicColor.down
                        signal {
                            CodexAssetIcon(url: CodexArtwork.icon(for: value.attribute), fallback: CodexFormat.attributeShortName(value.attribute), size: 16)
                            Text(CodexFormat.resistance(value.percent)).publicText(PublicTextStyle(12, .bold, color: tint))
                        }
                        .accessibilityLabel("\(value.attribute.rawValue) \(CodexFormat.percent(value.percent))")
                    }
                }
                .frame(minHeight: 44, alignment: .bottomLeading)
                .contentShape(.rect)
                if large && tab == .bossIntel {
                    signals
                } else {
                    Button { expand(.bossIntel) } label: { signals }
                        .buttonStyle(AgentsPressStyle())
                        .accessibilityHint("Shows resistances and stun windows in Boss Intel")
                        .accessibilityIdentifier("bossDossier.hero.signals")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func signal(@ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 5, content: content)
            .padding(.leading, 7)
            .padding(.trailing, 10)
            .frame(minHeight: 28)
            .publicSurface(CodexSheetStyle.flat(PublicColor.lcdGlass.opacity(0.72), shape: .capsule))
            .accessibilityElement(children: .combine)
    }

    private var title: some View {
        let name = switch board.bossName {
        case "Dead End Butcher": "Dead End\nButcher"
        case "Clockwork Sentinel": "Clockwork\nSentinel"
        default: board.bossName
        }
        return StationDisplayHeading(name, size: name.count > 22 ? 30 : 40, lineLimit: 3)
            .accessibilityLabel(board.bossName)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct BossDossierPanels<Content: View>: View {
    let tab: BossDossierTab
    let select: (BossDossierTab) -> Void
    @ViewBuilder let content: () -> Content
    @Environment(\.stationDrawerLandedLarge) private var large
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pull: CGFloat = 0

    var body: some View {
        if large {
            VStack(alignment: .leading, spacing: 16, content: content)
                .frame(maxWidth: .infinity, alignment: .leading)
                .offset(x: pull)
                .padding(16)
                .background { PublicMorphSurface(AgentSheetStyle.frontSlab) }
                .contentShape(.rect)
                .deckSwipe { distance in
                    if !reduceMotion { pull = DeckSwipe.offset(distance) }
                } end: { step in
                    withAnimation(PublicMotion.passLatch) { pull = 0 }
                    if let step { changeTab(step) }
                }
                .transition(.opacity.animation(PublicMotion.headFade))
        }
    }

    private func changeTab(_ step: Int) {
        let tabs = BossDossierTab.allCases
        guard let index = tabs.firstIndex(of: tab) else { return }
        let next = index + step
        if tabs.indices.contains(next) { select(tabs[next]) }
    }
}

private struct BossDossierTabs: View {
    let board: BossDossierBoard
    let tab: BossDossierTab
    let now: Date
    let readingRuns: Bool
    let select: (BossDossierTab) -> Void

    var body: some View {
        DrawerTabs(items: BossDossierTab.allCases, selection: tab, title: { $0.title }, symbol: { $0.symbol },
                   detail: detail, identifier: "bossDossier", select: select)
    }

    private func detail(_ item: BossDossierTab) -> String {
        switch item {
        case .thisCycle:
            switch board.cycleState {
            case .loading: return "Loading"
            case .unavailable: return "Unavailable"
            case .outsideRotation: return "Outside this cycle"
            case .listed: break
            }
            guard let cycle = board.cycleBrief else { return "" }
            let hours = max(0, Int(cycle.endsAt.timeIntervalSince(now) / 3_600))
            if hours >= 24 { return "\(hours / 24)D \(hours % 24)H LEFT" }
            return "\(hours)H LEFT"
        case .bossIntel:
            let count = board.phases.count
            if count == 0 { return "VIEW" }
            return count == 1 ? "1 PHASE" : "\(count) PHASES"
        case .yourRuns:
            if readingRuns { return "Loading" }
            let count = board.runs.count
            return count == 0 ? "NO RUNS" : count == 1 ? "1 RUN" : "\(count) RUNS"
        }
    }
}

private extension BossDossierTab {
    var symbol: String {
        switch self {
        case .thisCycle: "calendar"
        case .bossIntel: "scope"
        case .yourRuns: "list.bullet.rectangle"
        }
    }
}
