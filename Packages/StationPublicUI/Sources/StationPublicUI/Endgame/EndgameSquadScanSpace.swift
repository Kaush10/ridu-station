import StationCore
import StationDesignKit
import SwiftUI

enum EndgameSquadScanBeat: Equatable {
    case scope
    case scanning
    case results
}

struct EndgameSquadScanSpace: View {
    let inputs: PublicInputs
    let board: EndgameBoard
    let format: EndgameFormat
    let initialRecord: EndgameScanRecord?
    let onRecordScan: (EndgameScanRecord) async -> Void
    let onClose: () -> Void
    var onEdgeDragChanged: (CGFloat) -> Void = { _ in }
    var onEdgeDragEnded: (CGFloat, CGFloat) -> Void = { _, _ in }

    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @Namespace private var scanNamespace

    @State private var beat: EndgameSquadScanBeat = .scope
    @State private var bosses: [EndgameSquadScanBoss] = []
    @State private var pinsByEncounter: [String: Set<AgentID>] = [:]
    @State private var mode: EndgameSquadScanMode = .ranked
    @State private var deck: EndgameSquadScanDeck?
    @State private var activeOptionRank: Int? = 1
    @State private var whySquad: EndgameSquadScanSquad?
    @State private var showCustomSheet = false

    @State private var sweepLockedCount = 0
    @State private var sweepActiveBay = 0
    @State private var sweepStartTime = Date()
    @State private var scanTask: Task<Void, Never>?
    @State private var pinResolveTask: Task<Void, Never>?

    @State private var headerVisible = false
    @State private var metalKeyPulse = 0
    @State private var segmentPulse = 0
    @State private var successPulse = 0
    @State private var edgeDragging = false

    private var savedGroups: EndgameSquadScanSavedGroups {
        EndgameSquadScanPlanner.savedGroups(inputs: inputs, board: board)
    }

    private var solveContext: EndgameSquadScanSolveContext {
        EndgameSquadScanSolveContext(inputs: inputs, board: board)
    }

    private var rosterGap: EndgameSquadScanRosterGap? {
        EndgameSquadScanPlanner.rosterGap(inputs: inputs, context: solveContext)
    }

    private var activeOption: EndgameSquadScanOption? {
        guard let deck else { return nil }
        let targetRank = activeOptionRank ?? 1
        return deck.options.first { $0.rank == targetRank } ?? deck.options.first
    }

    var body: some View {
        ZStack {
            PublicColor.ground.ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                    .opacity(headerVisible ? 1 : 0)

                switch beat {
                case .scope:
                    scopeContent
                case .scanning:
                    if reduceMotion {
                        HStack(spacing: 10) {
                            PublicLoadingIndicator("Finding your squads").accessibilityHidden(true)
                            Text("Finding your squads…").publicText(EndgameStyle.rowTitle)
                        }
                        .padding(18)
                        .frame(maxWidth: .infinity)
                        .publicSurface(.well(radius: PublicRadius.well))
                        .padding(PublicMetric.gutter)
                        .accessibilityIdentifier("endgame.squadScan.livingScan")
                    } else {
                        scanningContent
                    }
                case .results:
                    if let deck {
                        resultsContent(deck: deck)
                    } else {
                        scopeContent
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .simultaneousGesture(leftEdgeReturnGesture)
        .sensoryFeedback(PublicHaptics.metalKey, trigger: metalKeyPulse)
        .sensoryFeedback(PublicHaptics.segment, trigger: segmentPulse)
        .sensoryFeedback(PublicHaptics.success, trigger: successPulse)
        .onChange(of: successPulse) { StationSound.play(.resolve) }
        .sheet(item: $whySquad) { squad in
            EndgameSquadWhySheet(squad: squad)
        }
        .sheet(isPresented: $showCustomSheet) {
            EndgameSquadCustomSheet(
                availableBosses: EndgameSquadScanPlanner.availableBosses(inputs: inputs, board: board),
                ownedAgents: EndgameSquadScanPlanner.ownedAgents(context: solveContext),
                initialBosses: bosses.isEmpty ? EndgameSquadScanPlanner.defaultBosses(inputs: inputs, board: board) : bosses,
                initialPins: pinsByEncounter
            ) { customBosses, customPins in
                bosses = customBosses
                pinsByEncounter = customPins
                // The sheet's lit key already landed its press: the scan starts without a second key tap.
                startLivingScan(bosses: customBosses, pins: customPins, mode: mode, keyTap: false)
            }
        }
        .onAppear {
            setupInitialState()
            if reduceMotion {
                headerVisible = true
            } else {
                withAnimation(PublicMotion.headFade.delay(0.06)) {
                    headerVisible = true
                }
            }
        }
        .onDisappear {
            scanTask?.cancel()
            pinResolveTask?.cancel()
            pinResolveTask = nil
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("endgame.squadScan.space")
    }

    // MARK: - Top Bar

    private var topBar: some View {
        ZStack {
            HStack {
                Button {
                    scanTask?.cancel()
                    pinResolveTask?.cancel()
                    onClose()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.left")
                            .fixedPublicFont(.symbol(17, .semibold))
                            .foregroundStyle(PublicColor.text)
                        Text("Endgame")
                            .publicText(EndgameStyle.scanBackBar)
                            .lineLimit(1)
                    }
                    .frame(minHeight: 44)
                    .publicHitOutset(horizontal: 6)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("endgame.squadScan.backButton")

                Spacer(minLength: 8)

                switch beat {
                case .scope:
                    let saved = savedGroups
                    let canScan = rosterGap == nil
                    if canScan || !saved.isEmpty {
                        EndgameSavedScansMenu(
                            saved: saved,
                            format: format,
                            compact: false,
                            onSelectRecord: restoreSavedRecord,
                            onStartNewScan: canScan ? { triggerCycleScan() } : nil
                        )
                    }
                case .scanning:
                    EndgameSavedScansMenu(
                        saved: savedGroups,
                        format: format,
                        compact: false,
                        dimmed: true,
                        onSelectRecord: restoreSavedRecord,
                        onStartNewScan: {}
                    )
                case .results:
                    modeAndHistoryMenu
                }
            }

            if beat == .results, pinResolveTask != nil {
                PublicLoadingIndicator("Updating squads")
            } else if beat == .results, let deck, let option = activeOption {
                VStack(spacing: 0) {
                    Text("Option #\(option.rank)")
                        .publicText(EndgameStyle.ceremonyHeaderTitle)
                        .lineLimit(1)
                    Text(deck.subtitle(for: option))
                        .publicText(EndgameStyle.ceremonyHeaderSub)
                        .lineLimit(1)
                }
                .frame(maxWidth: 164)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("endgame.squadScan.optionHeader")
            }
        }
        .padding(.horizontal, PublicMetric.gutter)
        .frame(height: 44)
    }

    private var modeAndHistoryMenu: some View {
        let cannotScan = rosterGap != nil
        return Menu {
            Section("Sort mode") {
                ForEach(EndgameSquadScanMode.allCases) { candidate in
                    Button {
                        switchMode(to: candidate)
                    } label: {
                        if candidate == mode {
                            Label(candidate.title, systemImage: "checkmark")
                        } else {
                            Text(candidate.title)
                        }
                    }
                }
            }
            .disabled(cannotScan)

            Section {
                Button("Customize bosses & pins…", systemImage: "slider.horizontal.3") {
                    showCustomSheet = true
                }
                Button("Rescan", systemImage: "arrow.clockwise") {
                    startLivingScan(bosses: bosses, pins: pinsByEncounter, mode: mode)
                }
            }
            .disabled(cannotScan)

            if !savedGroups.thisCycle.isEmpty {
                Section("This cycle") {
                    ForEach(savedGroups.thisCycle, id: \.self) { record in
                        Button(EndgameSquadScanPlanner.recordTitle(record, format: format)) {
                            restoreSavedRecord(record)
                        }
                    }
                }
            }
            if !savedGroups.earlierCycles.isEmpty {
                Section("Earlier cycles") {
                    ForEach(savedGroups.earlierCycles, id: \.self) { record in
                        Button(EndgameSquadScanPlanner.recordTitle(record, format: format)) {
                            restoreSavedRecord(record)
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(mode.title)
                    .publicText(EndgameStyle.scanMenuBar)
                    .lineLimit(1)
                    .fixedSize()
                Image(systemName: "chevron.up.chevron.down")
                    .fixedPublicFont(.symbol(11.5, .semibold))
                    .foregroundStyle(PublicColor.detail)
            }
            .frame(minHeight: 44)
            .publicHitOutset(horizontal: 8)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(mode.title) mode")
        .accessibilityIdentifier("endgame.squadScan.modeMenu")
    }

    // MARK: - Beat 1 · Scope Choice

    private var scopeContent: some View {
        let activeBosses = bosses.isEmpty ? EndgameSquadScanPlanner.defaultBosses(inputs: inputs, board: board) : bosses
        let closesText = EndgameSquadScanPlanner.closesAt(from: board).map {
            "Deadly Assault · closes in \(EndgameFormat.spanText($0.timeIntervalSince(inputs.now)))"
        } ?? "Deadly Assault · current rotation"
        let gap = rosterGap

        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Squad Scan")
                    .publicText(EndgameStyle.scanScopeTitle)
                    .accessibilityAddTraits(.isHeader)
                Text("Three squads from your roster, no repeated agents.")
                    .publicText(EndgameStyle.scanScopeSubtitle)
            }
            .padding(EdgeInsets(top: 10, leading: 20, bottom: 22, trailing: 20))

            VStack(spacing: 12) {
                VStack(spacing: 0) {
                    ZStack {
                        HStack(spacing: 3) {
                            ForEach(activeBosses) { boss in
                                scopeBossBay(boss)
                            }
                        }
                        .background(EndgameStyle.scanWellGround)
                        .clipShape(.rect(cornerRadius: EndgameStyle.scanScopeWellRadius))

                        CRTGlass(radius: EndgameStyle.scanScopeWellRadius, depth: .card).equatable()
                    }
                    .frame(height: 318)

                    Group {
                        if let gap { rosterGapRow(gap) } else { scanRow(closesText) }
                    }
                    .padding(EdgeInsets(top: 16, leading: 10, bottom: 8, trailing: 8))
                }
                .padding(8)
                .publicSurface(.slab(shape: .continuous(EndgameStyle.scanScopeRadius)))

                if gap == nil { customRow }
            }
            .padding(.horizontal, PublicMetric.gutter)

            Spacer(minLength: 16)

            if gap == nil {
                Text("Your roster · \(solveContext.agentCountText)")
                    .publicText(EndgameStyle.muted, color: PublicColor.faint)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 16)
                    .accessibilityIdentifier("endgame.squadScan.rosterFooter")
            }
        }
    }

    private func scanRow(_ closesText: String) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("This Cycle")
                    .publicText(EndgameStyle.scanCycleHeading)
                Text(closesText)
                    .publicText(EndgameStyle.detail)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

            Button(action: triggerCycleScan) {
                HStack(spacing: 7) {
                    Image(systemName: "viewfinder")
                        .fixedPublicFont(.symbol(16, .semibold))
                        .foregroundStyle(PublicColor.ground)
                    Text("Scan")
                        .publicText(EndgameStyle.scanButtonLabel)
                }
                .padding(.horizontal, 20)
                .frame(height: 44)
                .background { PublicSurface.litKey().equatable() }
                .contentShape(Capsule())
            }
            .buttonStyle(EndgamePressStyle())
            .accessibilityLabel("Scan This Cycle")
            .accessibilityIdentifier("endgame.squadScan.scanThisCycleButton")
        }
    }

    private func rosterGapRow(_ gap: EndgameSquadScanRosterGap) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(gap.title)
                    .publicText(EndgameStyle.scanCycleHeading)
                if let detail = gap.detail {
                    Text(detail)
                        .publicText(EndgameStyle.detail)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("endgame.squadScan.rosterGap")

            if let keyTitle = gap.keyTitle {
                LitKey(keyTitle) { closeRosterGap(gap) }
                    .fixedSize()
                    .accessibilityIdentifier("endgame.squadScan.rosterGapButton")
            } else {
                PublicLoadingIndicator(gap.title)
                    .accessibilityHidden(true)
                    .frame(width: 44, height: 44)
            }
        }
    }

    private var customRow: some View {
        Button {
            metalKeyPulse += 1
            showCustomSheet = true
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    PublicSurface.well(radius: PublicRadius.well).equatable()
                    Image(systemName: "slider.horizontal.3")
                        .fixedPublicFont(.symbol(16, .medium))
                        .foregroundStyle(PublicColor.figureDim)
                }
                .frame(width: 40, height: 40)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Custom")
                        .publicText(EndgameStyle.scanCustomTitle)
                    Text("Pick bosses or pin agents")
                        .publicText(EndgameStyle.detail, color: PublicColor.muted)
                        .lineLimit(1)
                }
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.right")
                    .fixedPublicFont(.symbol(13, .semibold))
                    .foregroundStyle(PublicColor.dimMetal)
            }
            .padding(EdgeInsets(top: 0, leading: 14, bottom: 0, trailing: 18))
            .frame(height: 68)
            .publicSurface(Self.customRowSurface)
            .contentShape(.rect(cornerRadius: PublicRadius.slab))
        }
        .buttonStyle(EndgamePressStyle())
        .accessibilityIdentifier("endgame.squadScan.customButton")
    }

    private func scopeBossBay(_ boss: EndgameSquadScanBoss) -> some View {
        let palette = EndgameStagePalette.forAttribute(boss.primaryWeakness)
        return GeometryReader { box in
            ZStack(alignment: .bottomLeading) {
                RadialGradient(
                    stops: [
                        .init(color: palette.core, location: 0),
                        .init(color: palette.mid, location: 0.50),
                        .init(color: palette.deep, location: 1),
                    ],
                    center: UnitPoint(x: 0.5, y: 0.85),
                    startRadius: 0,
                    endRadius: max(box.size.width, box.size.height) * 0.9
                )

                PublicRemoteImage(boss.art, focus: UnitPoint(x: 0.5, y: 0.3), knownSize: box.size)
                    .frame(width: box.size.width, height: box.size.height)

                LinearGradient(
                    stops: [
                        .init(color: palette.deep.opacity(0), location: 0),
                        .init(color: palette.deep.opacity(0.90), location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 110)

                LinearGradient(
                    stops: [
                        .init(color: palette.horizon.opacity(0), location: 0),
                        .init(color: palette.horizon.opacity(0.70), location: 0.5),
                        .init(color: palette.horizon.opacity(0), location: 1),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(height: 2)

                VStack(alignment: .leading, spacing: 6) {
                    Text(boss.rackLabel)
                        .publicText(EndgameStyle.scanScopeBayName)
                        .lineLimit(1)
                    if let attr = boss.primaryWeakness {
                        weaknessChip(attribute: attr, prefixed: false)
                    }
                }
                .padding(EdgeInsets(top: 0, leading: 12, bottom: 12, trailing: 8))
            }
            .frame(width: box.size.width, height: box.size.height)
            .clipped()
        }
        .matchedGeometryEffect(id: "bossBay.\(boss.id)", in: scanNamespace)
    }

    private static let customRowSurface = PublicSurface(
        shape: .continuous(PublicRadius.slab),
        paints: [.vertical([(0x232528FF, 0), (0x1C1D20FF, 1)])],
        shadows: [
            .inset(0, 1, 0, 0, 0xFFFFFF1F),
            .inset(0, 0, 0, 1, 0xFFFFFF0D),
            .outer(0, 0, 0, 1, 0x000000FF),
        ]
    )

    // MARK: - Beat 2 · Living Scan (Mid-Sweep)

    private var scanningContent: some View {
        let activeBosses = bosses.isEmpty ? EndgameSquadScanPlanner.defaultBosses(inputs: inputs, board: board) : bosses
        let topOption = deck?.options.first

        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Finding your squads")
                    .publicText(EndgameStyle.scanSweepTitle)
                    .accessibilityAddTraits(.isHeader)
                Text("\(solveContext.agentCountText) across \(activeBosses.count == 3 ? "three bosses" : "\(activeBosses.count) bosses")")
                    .publicText(EndgameStyle.scanScopeSubtitle)
            }
            .padding(EdgeInsets(top: 10, leading: 20, bottom: 18, trailing: 20))

            HStack(spacing: 6) {
                ForEach(Array(activeBosses.enumerated()), id: \.element.id) { index, boss in
                    let solvedSquad = topOption?.squads.first { $0.id == boss.id }
                    let isLocked = index < sweepLockedCount && solvedSquad != nil
                    let isSweeping = !isLocked && index == sweepActiveBay
                    scanningBay(boss: boss, squad: solvedSquad, isLocked: isLocked, isSweeping: isSweeping, bayIndex: index)
                }
            }
            .padding(.horizontal, PublicMetric.gutter)
            .frame(maxHeight: 540)

            VStack(spacing: 4) {
                Text(sweepPrimaryStatus(bosses: activeBosses))
                    .publicText(EndgameStyle.starsToGo)
                    .contentTransition(.opacity)
                Text(sweepSecondaryStatus(bosses: activeBosses))
                    .publicText(EndgameStyle.detail, color: PublicColor.muted)
                    .contentTransition(.opacity)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 22)
            .padding(.bottom, 16)
        }
        .accessibilityIdentifier("endgame.squadScan.livingScan")
    }

    private func scanningBay(boss: EndgameSquadScanBoss, squad: EndgameSquadScanSquad?,
                             isLocked: Bool, isSweeping: Bool, bayIndex: Int) -> some View {
        let palette = EndgameStagePalette.forAttribute(boss.primaryWeakness)
        return GeometryReader { box in
            ZStack(alignment: .topLeading) {
                RadialGradient(
                    stops: [
                        .init(color: palette.core, location: 0),
                        .init(color: palette.mid, location: 0.45),
                        .init(color: palette.deep, location: 1),
                    ],
                    center: UnitPoint(x: 0.5, y: 0.18),
                    startRadius: 0,
                    endRadius: box.size.height * 0.72
                )

                let artHeight = min(290, box.size.height * 0.54)
                PublicRemoteImage(boss.art, focus: UnitPoint(x: 0.5, y: 0.3),
                                  knownSize: CGSize(width: box.size.width, height: artHeight))
                    .frame(width: box.size.width, height: artHeight)
                    .overlay(alignment: .bottom) {
                        LinearGradient(
                            stops: [
                                .init(color: palette.deep.opacity(0), location: 0),
                                .init(color: palette.deep, location: 1),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: 110)
                    }

                LinearGradient(
                    stops: [
                        .init(color: palette.deep.opacity(0.85), location: 0),
                        .init(color: palette.deep.opacity(0), location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 64)

                Text(boss.rackLabel)
                    .publicText(EndgameStyle.scanSweepBayName)
                    .publicGlow(PublicColor.black.opacity(0.8), radius: 2, y: 1)
                    .padding(EdgeInsets(top: 12, leading: 12, bottom: 0, trailing: 8))

                VStack(spacing: 8) {
                    ForEach(0..<3, id: \.self) { slotIndex in
                        scanningSlot(squad: squad, slotIndex: slotIndex, isLocked: isLocked,
                                     isSweeping: isSweeping, palette: palette)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 48)

                if !isLocked && !reduceMotion {
                    VisibleActivity { running in
                        TimelineView(.animation(paused: !running)) { context in
                            let elapsed = context.date.timeIntervalSince(sweepStartTime) + Double(bayIndex) * 0.18
                            let cycle = elapsed.truncatingRemainder(dividingBy: 1.15) / 1.15
                            let yPosition = box.size.height * (0.14 + 0.74 * cycle)
                            VStack(spacing: 0) {
                                LinearGradient(
                                    stops: [
                                        .init(color: palette.horizon.opacity(0), location: 0),
                                        .init(color: palette.horizon.opacity(0.22), location: 1),
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                                .frame(height: 46)
                                LinearGradient(
                                    stops: [
                                        .init(color: palette.cone.opacity(0), location: 0),
                                        .init(color: palette.cone.opacity(0.95), location: 0.5),
                                        .init(color: palette.cone.opacity(0), location: 1),
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                                .frame(height: 2)
                                .publicGlow(palette.horizon.opacity(0.7), radius: 5)
                            }
                            .offset(y: yPosition - 48)
                        }
                    }
                    .allowsHitTesting(false)
                }

                EndgameSquadGradeLamp(
                    grade: isLocked ? squad?.grade : nil,
                    width: 44,
                    height: 4,
                    isScanning: isSweeping
                )
                .animation(PublicMotion.lipGlintFade, value: isLocked)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 20)

                CRTGlass(radius: PublicRadius.slab, depth: .card, knownSize: box.size).equatable()
            }
            .frame(width: box.size.width, height: box.size.height)
            .clipShape(.rect(cornerRadius: PublicRadius.slab))
        }
        .matchedGeometryEffect(id: "bossBay.\(boss.id)", in: scanNamespace)
    }

    @ViewBuilder private func scanningSlot(squad: EndgameSquadScanSquad?, slotIndex: Int,
                                           isLocked: Bool, isSweeping: Bool,
                                           palette: EndgameStagePalette) -> some View {
        let face = squad.flatMap { slotIndex < $0.agents.count ? $0.agents[slotIndex] : nil }
        if isLocked, let face {
            EndgameFaceChip(face: face, size: 56, radius: EndgameStyle.scanSweepPortraitRadius)
                .transition(.scale(scale: 0.92).combined(with: .opacity))
        } else if isSweeping, let face, slotIndex < 2 {
            EndgameFaceChip(face: face, size: 56, radius: EndgameStyle.scanSweepPortraitRadius)
                .opacity(slotIndex == 0 ? 1 : 0.65)
                .transition(.opacity)
        } else {
            RoundedRectangle(cornerRadius: EndgameStyle.scanSweepPortraitRadius)
                .fill(palette.deep.opacity(0.70))
                .overlay {
                    RoundedRectangle(cornerRadius: EndgameStyle.scanSweepPortraitRadius)
                        .strokeBorder(palette.horizon.opacity(0.25),
                                      style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
                .frame(width: 56, height: 56)
        }
    }

    private func sweepPrimaryStatus(bosses: [EndgameSquadScanBoss]) -> String {
        guard !bosses.isEmpty else { return "Finding your squads" }
        if sweepLockedCount >= bosses.count {
            return "Squads locked"
        }
        let target = bosses[min(sweepActiveBay, bosses.count - 1)]
        return "Locking \(target.rackLabel)"
    }

    private func sweepSecondaryStatus(bosses: [EndgameSquadScanBoss]) -> String {
        guard bosses.count >= 2 else { return "Checking your roster" }
        let locked = bosses.prefix(sweepLockedCount).map { "\($0.rackLabel) is set" }
        let remaining = bosses.dropFirst(min(bosses.count, sweepActiveBay + 1)).map { "\($0.rackLabel) scanning" }
        let parts = locked + remaining
        return parts.isEmpty ? "Checking synergy across rooms" : parts.joined(separator: " · ")
    }

    // MARK: - Beat 3 · Results Deck

    private func resultsContent(deck: EndgameSquadScanDeck) -> some View {
        let currentRank = activeOption?.rank ?? 1

        return VStack(spacing: 0) {
            if deck.isThinRoster {
                thinRosterPill
                    .padding(.top, 8)
            }

            GeometryReader { box in
                let pageWidth = max(260, box.size.width - PublicMetric.gutter * 2)
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 10) {
                        ForEach(deck.options) { option in
                            VStack(spacing: 10) {
                                ForEach(option.squads) { squad in
                                    bossMatchupCard(
                                        squad: squad,
                                        isActivePage: option.rank == currentRank
                                    )
                                }
                            }
                            .frame(width: pageWidth)
                            .id(option.rank)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal, PublicMetric.gutter)
                    .padding(.top, 10)
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $activeOptionRank)
                .onChange(of: activeOptionRank) { oldValue, newValue in
                    guard let oldValue, let newValue, oldValue != newValue else { return }
                    segmentPulse += 1
                }
            }
            .frame(height: 600)

            VStack(spacing: 10) {
                dotIndicator(count: deck.options.count, currentRank: currentRank)

                HStack(spacing: 8) {
                    Text("\(currentRank) of \(max(1, deck.options.count))")
                        .publicText(EndgameStyle.scanCounter)
                        .publicRoll(currentRank)
                    Circle()
                        .fill(PublicColor.dimMetal)
                        .frame(width: 3, height: 3)
                    Text(deck.options.count > 1 ? "Swipe for next option" : "Best fit for your roster")
                        .publicText(EndgameStyle.scanCounterHint)
                }

                HStack(spacing: 14) {
                    HStack(spacing: 5) {
                        Image(systemName: "lock.fill")
                            .fixedPublicFont(.symbol(10.5, .medium))
                            .foregroundStyle(EndgameStyle.scanHintIcon)
                        Text("Tap agent to pin")
                            .publicText(EndgameStyle.muted)
                    }
                    HStack(spacing: 5) {
                        Image(systemName: "info.circle")
                            .fixedPublicFont(.symbol(11, .medium))
                            .foregroundStyle(EndgameStyle.scanHintIcon)
                        Text("Tap grade for details")
                            .publicText(EndgameStyle.muted)
                    }
                }
                .padding(.top, 2)

                if !deck.unknownAgentNames.isEmpty {
                    Text("Skipped \(deck.unknownAgentNames.joined(separator: ", "))")
                        .publicText(EndgameStyle.caption, color: PublicColor.faint)
                        .lineLimit(1)
                        .padding(.horizontal, PublicMetric.gutter)
                }
            }
            .padding(.top, 16)
            .padding(.bottom, 12)
        }
        .accessibilityIdentifier("endgame.squadScan.resultsDeck")
    }

    private var thinRosterPill: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(EndgameStyle.scanAmberDot)
                .frame(width: 7, height: 7)
                .publicCastShadow(EndgameStyle.scanAmberDot.opacity(0.7), radius: 3, shape: .capsule)
            Text("Thin roster · includes stand-ins")
                .publicText(EndgameStyle.scanThinRoster)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .frame(height: 28)
        .publicSurface(.glassPill())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Thin roster, includes stand-ins")
        .accessibilityIdentifier("endgame.squadScan.thinRosterPill")
    }

    private func bossMatchupCard(squad: EndgameSquadScanSquad, isActivePage: Bool) -> some View {
        let isWhyOpen = whySquad?.id == squad.id
        return HStack(spacing: 0) {
            deckBossPanel(boss: squad.boss, matchGeometry: isActivePage)

            VStack(alignment: .leading, spacing: 0) {
                gradePillButton(squad: squad, isActive: isWhyOpen)

                Spacer(minLength: 8)

                HStack(spacing: 8) {
                    ForEach(0..<3, id: \.self) { index in
                        if index < squad.agents.count {
                            let face = squad.agents[index]
                            let agentID = AgentID(face.id)
                            let isPinned = squad.pinnedAgentIDs.contains(agentID)
                            agentSlotButton(face: face, agentID: agentID, encounterID: squad.id, isPinned: isPinned)
                        } else {
                            emptyAgentSlot
                        }
                    }
                }

                Spacer(minLength: 8)

                Text(squad.namesLine)
                    .publicText(EndgameStyle.scanAgentNames)
                    .lineLimit(1)
            }
            .padding(EdgeInsets(top: 18, leading: 16, bottom: 17, trailing: 16))
            .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .frame(height: 190)
        .publicSurface(.slab(shape: .continuous(EndgameStyle.scanCardRadius)))
        .clipShape(.rect(cornerRadius: EndgameStyle.scanCardRadius))
        .accessibilityIdentifier("endgame.squadScan.card.\(squad.id)")
    }

    private func deckBossPanel(boss: EndgameSquadScanBoss, matchGeometry: Bool) -> some View {
        let palette = EndgameStagePalette.forAttribute(boss.primaryWeakness)
        let panel = ZStack(alignment: .bottomLeading) {
            RadialGradient(
                stops: [
                    .init(color: palette.core, location: 0),
                    .init(color: palette.mid, location: 0.50),
                    .init(color: palette.deep, location: 1),
                ],
                center: UnitPoint(x: 0.5, y: 0.85),
                startRadius: 0,
                endRadius: 150
            )

            PublicRemoteImage(boss.art, focus: UnitPoint(x: 0.5, y: 0.3), knownSize: CGSize(width: 134, height: 190))
                .frame(width: 134, height: 190)

            LinearGradient(
                stops: [
                    .init(color: palette.deep.opacity(0), location: 0),
                    .init(color: palette.deep.opacity(0.92), location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 96)

            CRTGlass(radius: 0, depth: .card).equatable()

            LinearGradient(
                stops: [
                    .init(color: palette.horizon.opacity(0), location: 0),
                    .init(color: palette.horizon.opacity(0.60), location: 0.6),
                    .init(color: palette.horizon.opacity(0), location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(width: 2)
            .frame(maxWidth: .infinity, alignment: .trailing)

            VStack(alignment: .leading, spacing: 6) {
                Text(boss.rackLabel)
                    .publicText(EndgameStyle.scanDeckBossName)
                    .lineLimit(1)
                if let attr = boss.primaryWeakness {
                    weaknessChip(attribute: attr, prefixed: true)
                }
            }
            .padding(EdgeInsets(top: 0, leading: 12, bottom: 12, trailing: 8))
        }
        .frame(width: 134, height: 190)
        .clipped()

        return Group {
            if matchGeometry {
                panel.matchedGeometryEffect(id: "bossBay.\(boss.id)", in: scanNamespace)
            } else {
                panel
            }
        }
    }

    private func gradePillButton(squad: EndgameSquadScanSquad, isActive: Bool) -> some View {
        Button {
            metalKeyPulse += 1
            whySquad = squad
        } label: {
            HStack(spacing: 9) {
                EndgameSquadGradeLamp(grade: squad.grade, width: 16, height: 4)
                Text(squad.grade.word)
                    .publicText(EndgameStyle.scanGradeWord)
                if isActive {
                    Image(systemName: "chevron.up")
                        .fixedPublicFont(.symbol(10, .semibold))
                        .foregroundStyle(PublicColor.glassMuted)
                }
            }
            .padding(.leading, isActive ? 9 : 0)
            .padding(.trailing, isActive ? 10 : 0)
            .frame(height: isActive ? 26 : 20)
            .background {
                if isActive {
                    PublicSurface(
                        shape: .rounded(EndgameStyle.scanGradePillRadius),
                        paints: [.solid(EndgameStyle.scanActiveGradeFill)],
                        shadows: [.inset(0, 0, 0, 1, 0xFFFFFF12)]
                    )
                    .equatable()
                }
            }
            .offset(x: isActive ? -9 : 0)
            .publicHitOutset(horizontal: 10, vertical: 10)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(squad.grade.accessibilityLabel) for \(squad.boss.rackLabel). Show why.")
        .accessibilityIdentifier("endgame.squadScan.grade.\(squad.id)")
    }

    private func agentSlotButton(face: EndgameFace, agentID: AgentID, encounterID: String, isPinned: Bool) -> some View {
        Button {
            togglePin(agentID: agentID, encounterID: encounterID)
        } label: {
            ZStack(alignment: .topTrailing) {
                EndgameFaceChip(face: face, size: 62, radius: EndgameStyle.scanPortraitRadius)
                if isPinned {
                    EndgameSquadLockBadge()
                        .padding(4)
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                }
            }
            .frame(width: 62, height: 62)
        }
        .buttonStyle(EndgamePressStyle())
        .accessibilityLabel("\(face.name), \(isPinned ? "pinned, tap to unpin" : "tap to pin")")
        .accessibilityIdentifier("endgame.squadScan.agent.\(encounterID).\(face.id)")
    }

    private var emptyAgentSlot: some View {
        RoundedRectangle(cornerRadius: EndgameStyle.scanPortraitRadius)
            .fill(PublicColor.recess)
            .overlay {
                RoundedRectangle(cornerRadius: EndgameStyle.scanPortraitRadius)
                    .strokeBorder(PublicColor.dimMetal.opacity(0.45),
                                  style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            .frame(width: 62, height: 62)
            .accessibilityHidden(true)
    }

    private func dotIndicator(count: Int, currentRank: Int) -> some View {
        let clampedCount = max(1, min(count, 10))
        return HStack(spacing: 7) {
            ForEach(1...clampedCount, id: \.self) { rank in
                let isCurrent = rank == currentRank
                RoundedRectangle(cornerRadius: EndgameStyle.scanDotRadius)
                    .fill(isCurrent ? PublicColor.text : PublicColor.machined)
                    .frame(width: isCurrent ? 18 : 6, height: 6)
                    .publicCastShadow(isCurrent ? PublicColor.white.opacity(0.35) : .clear,
                                      radius: 3, shape: .capsule)
            }
        }
        .frame(height: 6)
        .animation(PublicMotion.reducedToFade(PublicMotion.tabSnap, reduceMotion), value: currentRank)
        .accessibilityHidden(true)
    }

    private func weaknessChip(attribute: Attribute, prefixed: Bool) -> some View {
        let label = prefixed ? "Weak · \(Self.attributeTitle(attribute))" : Self.attributeTitle(attribute)
        return HStack(spacing: 4) {
            EndgameAttributeGlyph(attribute: attribute, size: 14)
            Text(label)
                .publicText(EndgameStyle.stageChip)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(EdgeInsets(top: 2, leading: 4, bottom: 2, trailing: 7))
        .background(EndgameStyle.stageChipGround, in: .rect(cornerRadius: EndgameStyle.scanChipRadius))
    }

    private static func attributeTitle(_ attribute: Attribute) -> String {
        switch attribute {
        case .fire: "Fire"
        case .ice: "Ice"
        case .electric: "Electric"
        case .ether: "Ether"
        case .physical: "Physical"
        case .wind: "Wind"
        default: attribute.rawValue.capitalized
        }
    }

    // MARK: - Actions & Off-Main-Actor Solver

    private func setupInitialState() {
        let defaultBosses = EndgameSquadScanPlanner.defaultBosses(inputs: inputs, board: board)
        bosses = defaultBosses
        prefetchBossArt(defaultBosses)

        if let initialRecord {
            restoreSavedRecord(initialRecord)
        }
    }

    private func prefetchBossArt(_ targetBosses: [EndgameSquadScanBoss]) {
        let urls = targetBosses.compactMap(\.art)
        guard !urls.isEmpty else { return }
        let scopePixels = PublicImageCache.bucketedPixelSize(CGSize(width: 318, height: 318), scale: displayScale)
        let deckPixels = PublicImageCache.bucketedPixelSize(CGSize(width: 134, height: 190), scale: displayScale)
        Task.detached(priority: .userInitiated) {
            for url in urls {
                _ = await PublicImageCache.shared.image(for: url, maxPixelSize: scopePixels)
                if deckPixels != scopePixels {
                    _ = await PublicImageCache.shared.image(for: url, maxPixelSize: deckPixels)
                }
            }
        }
    }

    private func triggerCycleScan() {
        let cycleBosses = EndgameSquadScanPlanner.defaultBosses(inputs: inputs, board: board)
        bosses = cycleBosses
        pinsByEncounter = [:]
        startLivingScan(bosses: cycleBosses, pins: [:], mode: mode)
    }

    private func startLivingScan(bosses targetBosses: [EndgameSquadScanBoss],
                                 pins targetPins: [String: Set<AgentID>],
                                 mode targetMode: EndgameSquadScanMode,
                                 keyTap: Bool = true) {
        scanTask?.cancel()
        pinResolveTask?.cancel()
        pinResolveTask = nil
        if keyTap { metalKeyPulse += 1 }
        prefetchBossArt(targetBosses)

        let context = solveContext
        sweepLockedCount = 0
        sweepActiveBay = 0
        sweepStartTime = .now

        if reduceMotion {
            beat = .scanning
            scanTask = Task {
                let output = await EndgameSquadScanPlanner.solve(
                    bosses: targetBosses, pinsByEncounter: targetPins, mode: targetMode, context: context)
                guard !Task.isCancelled else { return }
                guard !output.deck.options.isEmpty else {
                    withAnimation(PublicMotion.afterglowStageReducedFade) { beat = .scope }
                    return
                }
                withAnimation(PublicMotion.afterglowStageReducedFade) {
                    deck = output.deck
                    activeOptionRank = output.deck.options.first?.rank ?? 1
                    beat = .results
                }
                successPulse += 1
                if let record = output.record {
                    await onRecordScan(record)
                }
            }
            return
        }

        withAnimation(PublicMotion.afterglowStage) {
            beat = .scanning
        }

        scanTask = Task {
            async let solving = EndgameSquadScanPlanner.solve(
                bosses: targetBosses, pinsByEncounter: targetPins, mode: targetMode, context: context)
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            let output = await solving
            guard !Task.isCancelled else { return }
            guard !output.deck.options.isEmpty else {
                withAnimation(PublicMotion.afterglowStage) { beat = .scope }
                return
            }

            deck = output.deck
            activeOptionRank = output.deck.options.first?.rank ?? 1

            let count = max(1, targetBosses.count)
            for index in 0..<count {
                sweepActiveBay = index
                try? await Task.sleep(for: .milliseconds(index == 0 ? 240 : 180))
                guard !Task.isCancelled else { return }
                withAnimation(PublicMotion.ceremonyStamp) {
                    sweepLockedCount = index + 1
                    sweepActiveBay = min(count - 1, index + 1)
                }
                segmentPulse += 1
            }

            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }

            withAnimation(PublicMotion.afterglowStage) {
                beat = .results
            }
            successPulse += 1

            if let record = output.record {
                await onRecordScan(record)
            }
        }
    }

    private func closeRosterGap(_ gap: EndgameSquadScanRosterGap) {
        switch gap {
        case .reading: break
        case .signIn: navigation.present(.accountPage(.signIn), on: .endgame)
        case .verify, .chroniclePrivate: navigation.present(.accountPage(.verify), on: .endgame)
        case .refreshHoYoLAB: Task { await station.retryReads() }
        case .refreshShowcase: Task { await station.refreshShowcase() }
        }
    }

    private func togglePin(agentID: AgentID, encounterID: String) {
        guard rosterGap == nil else { return }
        let nextPins = EndgameSquadScanPlanner.toggledPins(
            agentID: agentID,
            encounterID: encounterID,
            in: pinsByEncounter,
            availableIDs: solveContext.rosterAgentIDs
        )
        guard nextPins != pinsByEncounter else { return }
        metalKeyPulse += 1
        pinsByEncounter = nextPins
        resolveInPlace(bosses: bosses, pins: nextPins, mode: mode)
    }

    private func switchMode(to newMode: EndgameSquadScanMode) {
        guard newMode != mode else { return }
        metalKeyPulse += 1
        mode = newMode
        resolveInPlace(bosses: bosses, pins: pinsByEncounter, mode: newMode)
    }

    private func resolveInPlace(bosses targetBosses: [EndgameSquadScanBoss],
                                pins targetPins: [String: Set<AgentID>],
                                mode targetMode: EndgameSquadScanMode) {
        pinResolveTask?.cancel()
        let context = solveContext
        pinResolveTask = Task {
            let output = await EndgameSquadScanPlanner.solve(
                bosses: targetBosses, pinsByEncounter: targetPins, mode: targetMode, context: context)
            guard !Task.isCancelled else { return }
            pinResolveTask = nil
            withAnimation(PublicMotion.reducedToFade(PublicMotion.afterglowStage, reduceMotion)) {
                deck = output.deck
                activeOptionRank = output.deck.options.first?.rank ?? 1
                if let openWhy = whySquad,
                   let refreshed = output.deck.options.first?.squads.first(where: { $0.id == openWhy.id }) {
                    whySquad = refreshed
                }
            }
            if let record = output.record {
                await onRecordScan(record)
            }
        }
    }

    private func restoreSavedRecord(_ record: EndgameScanRecord) {
        scanTask?.cancel()
        pinResolveTask?.cancel()
        pinResolveTask = nil
        let context = solveContext
        let restored = EndgameSquadScanPlanner.restore(record: record, context: context)
        bosses = restored.bosses
        pinsByEncounter = restored.pinsByEncounter
        mode = restored.mode
        prefetchBossArt(restored.bosses)
        withAnimation(PublicMotion.reducedToFade(PublicMotion.afterglowStage, reduceMotion)) {
            deck = restored
            activeOptionRank = restored.options.first?.rank ?? 1
            beat = .results
        }
    }

    private var leftEdgeReturnGesture: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { value in
                if !edgeDragging {
                    guard value.startLocation.x <= 28,
                          value.translation.width > abs(value.translation.height),
                          value.translation.width > 0 else { return }
                    edgeDragging = true
                }
                onEdgeDragChanged(max(0, value.translation.width))
            }
            .onEnded { value in
                guard edgeDragging else { return }
                edgeDragging = false
                onEdgeDragEnded(max(0, value.translation.width), value.velocity.width)
            }
    }
}
