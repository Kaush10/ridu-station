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
    @State private var phaseIndex = 0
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
    }

    var body: some View {
        let inputs = station.inputs
        let name = pagedName ?? bossName
        let board = BossDossierBoard(inputs, bossName: name, cycleId: cycleId)
        let format = EndgameFormat(region: inputs.region)

        StationDrawer(.heroPeek, layout: .plain, prefersFull: tab != .thisCycle || CodexDrawerFixture.opensFull) {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 12) {
                    CodexSavedStatus(offline: inputs.isOffline || inputs.companion.isOffline,
                                     date: board.offlineSavedAt, region: inputs.region)
                    BossDossierFront(board: board, tab: tab, onPage: { page(board, direction: $0) })
                }
                .stationHero()

                BossDossierPanels(board: board, tab: tab, select: select) {
                    switch tab {
                    case .thisCycle:
                        BossCyclePanel(board: board) { buff in
                            navigation.present(.stageBuffs(cycleId: board.cycleBrief?.cycleId, buffName: buff), on: root)
                        } showIntel: {
                            select(.bossIntel)
                        }
                    case .bossIntel:
                        BossIntelPanel(board: board, phaseIndex: $phaseIndex, loading: read.loading,
                                       offline: inputs.isOffline || inputs.companion.isOffline) {
                            read.retry()
                        }
                    case .yourRuns:
                        BossRunsPanel(board: board, format: format, presentBuild: { navigation.presentBuild(of: $0, on: root) },
                                      openCycle: openCycle)
                    }
                }
            }
            .padding(.top, 22)
            .padding(.horizontal, PublicMetric.gutter)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } footer: {
            BossDossierTabs(board: board, tab: tab, now: inputs.now, select: select)
        }
        .sensoryFeedback(PublicHaptics.segment, trigger: tab)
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
            withAnimation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion)) { tab = next }
        }
    }

    private func select(_ next: BossDossierTab) {
        guard next != tab else { return }
        withAnimation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion)) { tab = next }
        navigation.present(.bossDossier(bossName: bossName, cycleId: cycleId, tab: next), on: root)
    }

    private func page(_ board: BossDossierBoard, direction: Int) {
        guard let index = board.cycleBossNames.firstIndex(of: board.bossName),
              board.cycleBossNames.indices.contains(index + direction) else { return }
        withAnimation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion)) {
            pagedName = board.cycleBossNames[index + direction]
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
    let onPage: (Int) -> Void
    @Environment(\.stationDrawerLandedLarge) private var large
    @Environment(\.stationSheetSurface) private var surface

    private let radius: CGFloat = 28

    var body: some View {
        Group {
            if large, tab != .thisCycle {
                compact
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    crt
                    if !large, board.stageBrief != nil { halfCycle }
                }
            }
        }
        .deckFace(board.bossName)
        .deckPager(enabled: board.cycleBossNames.count > 1 && board.cycleBossNames.contains(board.bossName), page: onPage)
    }

    private var halfCycle: some View {
        VStack(alignment: .leading, spacing: 8) {
            EndgameHairline()
            BossCycleReadout(board: board)
            if let headline = stageHeadline {
                Text(headline)
                    .publicText(PublicTextStyle(13, color: PublicColor.figureDim))
                    .lineLimit(1)
            }
        }
    }

    private var stageHeadline: String? {
        guard let stage = board.stageBrief else { return nil }
        guard case .triggerAndPayoff(_, let payoff) = stage.stageMechanic.summary,
              let keyword = stage.stageMechanic.spans.first(where: { $0.kind == .keyword })?.text
        else { return stage.stageHeadline }
        let subject = "the \(board.shortName) "
        let effect = payoff.lowercased().hasPrefix(subject.lowercased()) ? String(payoff.dropFirst(subject.count)) : payoff
        return "\(keyword)  →  \(effect.trimmingCharacters(in: CharacterSet(charactersIn: ".")))"
    }

    private var crt: some View {
        ZStack(alignment: .bottomLeading) {
            PublicColor.sidebarChamber.opacity(surface == .glass ? 0.65 : 1)
            if let art = board.art {
                PublicFramedImage(art, framing: board.crop.cacheName, place: board.crop.place) { Color.clear }
                    .frame(width: 300 * board.dockedScale, height: 248)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .accessibilityHidden(true)
                LinearGradient(stops: [.init(color: PublicColor.sidebarChamber.opacity(0.86), location: 0),
                                       .init(color: PublicColor.sidebarChamber.opacity(0.55), location: 0.45),
                                       .init(color: .clear, location: 0.85)],
                               startPoint: .leading, endPoint: .trailing)
                LinearGradient(colors: [.clear, PublicColor.sidebarChamber.opacity(0.68)],
                               startPoint: .center, endPoint: .bottom)
            } else {
                Text(EndgameArt.initials(of: board.bossName))
                    .publicText(PublicTextStyle(100, .black, expanded: true, tracking: -0.02, color: PublicColor.bezel))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(.top, 36)
                    .padding(.trailing, 18)
                    .accessibilityHidden(true)
            }
            Color.clear.crtGlass(radius: radius, depth: .hero)
            identity.padding(18)
        }
        .frame(height: 248)
        .clipShape(.rect(cornerRadius: radius))
        .overlay(alignment: .top) {
            HStack {
                Text(board.pager).publicText(PublicTextStyle(12, .bold, tabular: true, color: PublicColor.lcdInk))
                Spacer(minLength: 0)
                if board.art == nil { Text("NO ART ON FILE").publicText(CodexSheetStyle.kicker, color: PublicColor.faint) }
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
        }
    }

    private var identity: some View {
        VStack(alignment: .leading, spacing: 0) {
            let tags = [board.intel?.tier, board.intel?.type, board.intel?.faction].compactMap { $0 }
            if !tags.isEmpty {
                Text(tags.joined(separator: " · ").uppercased())
                    .publicText(CodexSheetStyle.kicker, color: PublicColor.figureDim)
                    .lineLimit(2)
                    .frame(maxWidth: 206, alignment: .leading)
                    .padding(.bottom, 8)
            }
            title(size: 40, compact: false)
            if board.intel != nil || board.stageBrief != nil {
                PublicFlowLayout(spacing: 6, lineSpacing: 6) {
                    let values = board.resistanceRows(phaseIndex: 0)
                    ForEach(values.filter { $0.percent != 0 }) { value in
                        let tint = value.percent < 0 ? PublicColor.up : PublicColor.down
                        signal {
                            CodexAssetIcon(url: CodexArtwork.icon(for: value.attribute), fallback: CodexFormat.attributeShortName(value.attribute), size: 16)
                            Text(CodexFormat.resistance(value.percent)).publicText(PublicTextStyle(12, .bold, color: tint))
                        }
                        .accessibilityLabel("\(value.attribute.rawValue) \(CodexFormat.percent(value.percent))")
                    }
                    if let duration = board.primaryStun.duration {
                        signal {
                            Text("STUN").publicText(CodexSheetStyle.kicker, color: PublicColor.figureDim)
                            let multiplier = board.primaryStun.multiplier.map { " · \(CodexFormat.stunMultiplier($0))" } ?? ""
                            Text(CodexFormat.stunDuration(duration) + multiplier).publicText(PublicTextStyle(12, .bold))
                        }
                    }
                }
                .padding(.top, 14)
                .accessibilityIdentifier("bossDossier.hero.signals")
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

    private func title(size: CGFloat, compact: Bool) -> some View {
        let name = switch (board.bossName, compact) {
        case ("Dead End Butcher", false): "Dead End\nButcher"
        case ("Clockwork Sentinel", false): "Clockwork\nSentinel"
        default: board.bossName
        }
        return StationDisplayHeading(name, size: size, lineLimit: compact ? 1 : 2)
            .accessibilityLabel(board.bossName)
            .accessibilityAddTraits(.isHeader)
    }

    private var compact: some View {
        HStack(spacing: 12) {
            ZStack {
                PublicColor.sidebarChamber
                if let art = board.art {
                    PublicRemoteImage(art, focus: UnitPoint(x: 0.5, y: 0.2))
                } else {
                    Text(EndgameArt.initials(of: board.bossName))
                        .publicText(PublicTextStyle(32, .black, expanded: true, color: PublicColor.machined))
                }
            }
            .frame(width: 84, height: 74)
            .clipped()
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                title(size: 22, compact: true)
                let tags = [board.intel?.type, board.intel?.faction].compactMap { $0 }
                if !tags.isEmpty {
                    Text(tags.joined(separator: " · "))
                        .publicText(PublicTextStyle(12, .semibold, color: PublicColor.figureDim))
                        .lineLimit(1)
                } else if board.art == nil {
                    Text("NO ART ON FILE").publicText(CodexSheetStyle.kicker, color: PublicColor.faint)
                }
            }
            Spacer(minLength: 0)
            Text(board.pager).publicText(PublicTextStyle(10, .medium, tracking: 0.08, color: PublicColor.onAirPhosphor))
                .lineLimit(1)
        }
        .padding(.trailing, 10)
        .frame(height: 74)
        .publicSurface(CodexSheetStyle.flat(PublicColor.sidebarChamber, shape: .rounded(PublicRadius.lcd)))
        .crtGlass(radius: PublicRadius.lcd, depth: .strip)
        .clipShape(.rect(cornerRadius: PublicRadius.lcd))
        .padding(5)
        .publicSurface(CodexSheetStyle.flat(PublicColor.bezel, shape: .rounded(PublicRadius.drawerTile)))
        .padding(.trailing, 12)
        .background(alignment: .trailing) {
            Color.clear.publicSurface(CodexSheetStyle.flat(PublicColor.sidebarGround.opacity(0.7),
                                                           shape: .rounded(PublicRadius.well)))
                .frame(width: 40, height: 68)
        }
    }
}

private struct BossDossierPanels<Content: View>: View {
    let board: BossDossierBoard
    let tab: BossDossierTab
    let select: (BossDossierTab) -> Void
    @ViewBuilder let content: () -> Content
    @Environment(\.stationDrawerLandedLarge) private var large

    var body: some View {
        if large {
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14, content: content)
                        .padding(.horizontal, 16)
                        .padding(.top, 14)
                        .padding(.bottom, 16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .deckFace(tab)
                .task(id: board.intel != nil) {
                    if CodexDrawerFixture.matches("06.4b"), board.intel != nil {
                        await Task.yield()
                        scroll.scrollTo("boss.stun", anchor: .top)
                    }
                }
            }
            .background { PublicSlabBacking(cornerRadius: 28, contact: true) }
            .clipShape(.rect(cornerRadius: 28))
            .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded(changeTab))
        }
    }

    private func changeTab(_ drag: DragGesture.Value) {
        guard let step = DeckSwipe.step(drag.translation, predicted: drag.predictedEndTranslation) else { return }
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
    let select: (BossDossierTab) -> Void
    @Environment(\.stationDrawerLandedLarge) private var large

    var body: some View {
        if large {
            HStack(spacing: 6) {
                ForEach(BossDossierTab.allCases) { item in
                    let selected = item == tab
                    let ink = selected ? PublicColor.chromePolishedInk : PublicColor.a1Green
                    Button { select(item) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title.uppercased())
                                .publicText(PublicTextStyle(11, .semibold, tracking: 0.06, color: ink.opacity(0.7)))
                            Text(detail(item))
                                .publicText(PublicTextStyle(13, selected ? .bold : .semibold, tracking: 0.02, color: ink))
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 11)
                        .frame(maxWidth: .infinity, minHeight: 70, alignment: .bottomLeading)
                        .publicSurface(selected ? DeckSlab.satinTab : DeckSlab.darkTab)
                        .contentShape(.rect)
                    }
                    .buttonStyle(DeckTabPressStyle(selected: selected))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("bossDossier.tab.\(item.rawValue)")
                }
            }
            .padding(.horizontal, 12)
            .padding(.horizontal, PublicMetric.gutter)
            .padding(.bottom, 6)
            .accessibilityIdentifier("bossDossier.tabs")
        }
    }

    private func detail(_ item: BossDossierTab) -> String {
        switch item {
        case .thisCycle:
            guard board.stageBrief != nil, let cycle = board.cycleBrief else { return "NOT LISTED" }
            let hours = max(0, Int(cycle.endsAt.timeIntervalSince(now) / 3_600))
            if hours >= 24 { return "\(hours / 24)D \(hours % 24)H LEFT" }
            return "\(hours)H LEFT"
        case .bossIntel:
            let count = board.phases.count
            if count == 0 { return "VIEW" }
            return count == 1 ? "1 PHASE" : "\(count) PHASES"
        case .yourRuns:
            let count = board.runs.count
            return count == 0 ? "NO RUNS" : count == 1 ? "1 RUN" : "\(count) RUNS"
        }
    }
}
