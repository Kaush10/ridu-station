import StationCore
import StationDesignKit
import SwiftUI

#if DEBUG
nonisolated enum EndgameAfterglowDebugStage: String, CaseIterable, Sendable {
    case stage2
    case stage3
}
#endif

struct EndgameAfterglowSheet: View {
    let plan: EndgameAfterglowPlan
    let initialBossName: String?
    let format: EndgameFormat
    let onShare: (EndgameCycleRef) -> Void
    #if DEBUG
    var debugStage: EndgameAfterglowDebugStage?
    #endif

    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var stage: Stage = .beat(index: 0)
    @State private var beatPhase: BeatPhase = .entering
    @State private var stageLight: Double = 0.6
    @State private var displayScore = 0
    @State private var litStars = 0
    @State private var pulsingStarIndex: Int?
    @State private var stampVisible = false
    @State private var stampScale: CGFloat = 1.25
    @State private var stampSplit: CGFloat = 6
    @State private var showsNextPeek = false
    @State private var beatTask: Task<Void, Never>?
    @State private var acknowledgedBeats: Set<String> = []

    @State private var triptychRevealed = 0
    @State private var nineStamped = false
    @State private var nineScale: CGFloat = 1.25
    @State private var displayCycleScore = 0
    @State private var stickerPopped = false
    @State private var trophyMinted = false
    @State private var cycleAcknowledged = false

    @State private var liftPulse = 0
    @State private var starPulse = 0
    @State private var successPulse = 0
    @State private var trophyPulse = 0

    private enum Stage: Equatable {
        case beat(index: Int)
        case cycleComplete
    }

    private enum BeatPhase: Equatable {
        case entering
        case rolling
        case stars
        case stamped
        case readyToAdvance
    }

    var body: some View {
        let companion = station.inputs.companion
        let remoteArt = station.inputs.remoteArt
        GeometryReader { box in
            ZStack(alignment: .top) {
                LinearGradient(colors: [EndgameStyle.sheetTop, EndgameStyle.sheetMid, EndgameStyle.sheetBottom],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()

                switch stage {
                case .beat(let index):
                    if plan.beats.indices.contains(index) {
                        stage2Body(beat: plan.beats[index], index: index, height: box.size.height)
                    } else {
                        stage3Body(height: box.size.height, companion: companion, remoteArt: remoteArt)
                    }
                case .cycleComplete:
                    stage3Body(height: box.size.height, companion: companion, remoteArt: remoteArt)
                }

                topChrome
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
        .presentationCornerRadius(EndgameStyle.trophyDrawerRadius)
        .presentationDragIndicator(.hidden)
        .sensoryFeedback(PublicHaptics.afterglowLift, trigger: liftPulse)
        .sensoryFeedback(PublicHaptics.afterglowStar, trigger: starPulse)
        .sensoryFeedback(PublicHaptics.success, trigger: successPulse)
        .sensoryFeedback(PublicHaptics.afterglowTrophy, trigger: trophyPulse)
        .onAppear { startCeremony() }
        .task {
            if station.inputs.remoteArt, station.inputs.companion.riduStroll == nil {
                await station.loadRiduStroll()
            }
        }
        .onDisappear { beatTask?.cancel() }
    }

    private var topChrome: some View {
        VStack(spacing: 7) {
            Capsule()
                .fill(EndgameStyle.grabberInk)
                .frame(width: 36, height: 5)
                .padding(.top, 5)
            HStack(spacing: 12) {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .fixedPublicFont(.symbol(15, .semibold))
                        .foregroundStyle(PublicColor.text)
                        .frame(width: PublicMetric.tap, height: PublicMetric.tap)
                        .publicSurface(.glass(shape: .capsule))
                }
                .buttonStyle(EndgamePressStyle())
                .accessibilityLabel("Close")

                VStack(spacing: 0) {
                    Text("Deadly Assault")
                        .publicText(EndgameStyle.ceremonyHeaderTitle)
                        .shadow(color: PublicColor.black.opacity(0.7), radius: 2, y: 1)
                    Text(headerSubtitle)
                        .publicText(EndgameStyle.ceremonyHeaderSub)
                        .shadow(color: PublicColor.black.opacity(0.7), radius: 2, y: 1)
                }
                .frame(maxWidth: .infinity)

                Button {
                    let ref = EndgameCycleRef(.assault, plan.cycleID)
                    dismiss()
                    onShare(ref)
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .fixedPublicFont(.symbol(16, .medium))
                        .foregroundStyle(PublicColor.text)
                        .frame(width: PublicMetric.tap, height: PublicMetric.tap)
                        .publicSurface(.glass(shape: .capsule))
                }
                .buttonStyle(EndgamePressStyle())
                .accessibilityLabel("Share trophy card")
            }
            .padding(.horizontal, 16)
        }
        .zIndex(3)
    }

    private var headerSubtitle: String {
        switch stage {
        case .beat(let index):
            let total = max(1, plan.beats.count)
            return "New result · \(min(index + 1, total)) of \(total)"
        case .cycleComplete:
            return "Cycle complete · \(format.range(plan.opens, plan.closes))"
        }
    }

    @ViewBuilder
    private func stage2Body(beat: EndgameAfterglowBeat, index: Int, height: CGFloat) -> some View {
        let palette = EndgameStagePalette.forAttribute(beat.boss.weaknesses.first, hero: true)
        let stageHeight = min(452, max(320, height * 0.56))
        let nextBeat = plan.beats.indices.contains(index + 1) ? plan.beats[index + 1] : nil
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                ZStack(alignment: .bottomLeading) {
                    EndgameBossStage(url: beat.boss.art, name: beat.boss.shortName,
                                     weakness: beat.boss.weaknesses.first,
                                     mode: .ceremony(lightProgress: stageLight))
                        .frame(height: stageHeight)
                    LinearGradient(colors: [palette.deep.opacity(0.85), palette.deep.opacity(0)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: 96)
                        .frame(maxHeight: .infinity, alignment: .top)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(beat.boss.name)\(beat.isRerun ? " · rerun" : "")")
                            .publicText(EndgameStyle.ceremonyBossSub)
                            .shadow(color: PublicColor.black.opacity(0.8), radius: 2, y: 1)
                        if beat.isNewBest {
                            EndgameChromaticStamp(text: "NEW BEST", size: 40,
                                                  split: reduceMotion ? 2 : stampSplit)
                                .scaleEffect(reduceMotion ? 1 : stampScale, anchor: .leading)
                                .opacity(stampVisible ? 1 : 0)
                        } else {
                            Text(beat.kind == .thirdStar ? "Third star" : "New star")
                                .publicText(EndgameStyle.ceremonyThirdStarTitle)
                                .opacity(stampVisible ? 1 : 0)
                        }
                    }
                    .padding(EdgeInsets(top: 0, leading: 20, bottom: 18, trailing: 20))
                }
                .frame(height: stageHeight)
                .clipped()

                VStack(spacing: 14) {
                    HStack(spacing: 14) {
                        ForEach(0..<EndgameStars.perBoss, id: \.self) { starIndex in
                            ceremonyStarSocket(
                                index: starIndex,
                                isLit: starIndex < litStars,
                                isFresh: starIndex >= beat.previousStars && starIndex < litStars,
                                isLitKey: starIndex == 2 && litStars >= 3,
                                isPressed: pulsingStarIndex == starIndex,
                                palette: palette
                            )
                        }
                    }

                    VStack(spacing: 2) {
                        PublicFigure(EndgameFormat.number(displayScore), style: EndgameStyle.ceremonyScoreHero)
                            .shadow(color: palette.horizon.opacity(0.25), radius: 12)
                            .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(displayScore)))
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(EndgameFormat.signed(beat.deltaScore))
                                .publicText(EndgameStyle.ceremonyScoreDelta)
                            if beat.isNewBest {
                                Text(beat.previousScore > 0
                                     ? "personal best · was \(EndgameFormat.number(beat.previousScore))"
                                     : "personal best")
                                    .publicText(EndgameStyle.ceremonyScoreSub)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                            } else if beat.previousScore > 0 {
                                Text("was \(EndgameFormat.number(beat.previousScore))")
                                    .publicText(EndgameStyle.ceremonyScoreSub)
                            }
                        }
                        .opacity(stampVisible ? 1 : 0)
                        .offset(y: stampVisible || reduceMotion ? 0 : 8)
                    }

                    ceremonyCycleRail(activeBeat: beat, currentBossLit: litStars)
                        .padding(.top, 4)
                }
                .padding(EdgeInsets(top: 22, leading: 20, bottom: 0, trailing: 20))

                Spacer(minLength: 0)
            }
            .contentShape(.rect)
            .onTapGesture { handleStage2Tap(beat: beat, index: index) }

            if let nextBeat {
                nextBeatPeekCard(nextBeat: nextBeat)
                    .padding(.horizontal, 24)
                    .offset(y: showsNextPeek ? 22 : 120)
                    .opacity(showsNextPeek ? 1 : 0)
                    .onTapGesture { advanceFromBeat(index: index) }
            }
        }
    }

    private func ceremonyStarSocket(index: Int, isLit: Bool, isFresh: Bool, isLitKey: Bool,
                                    isPressed: Bool, palette: EndgameStagePalette) -> some View {
        let side: CGFloat = isLitKey ? 52 : 44
        let iconSize: CGFloat = isLitKey ? 28 : 24
        return Group {
            if isLitKey {
                ZStack {
                    PublicSurface(shape: .rounded(EndgameStyle.ceremonyLitStarRadius),
                                  paints: [.vertical([(0xFFFFFFFF, 0), (0xECEEF0FF, 0.55), (0xD4D7DBFF, 1)])],
                                  shadows: [.inset(0, 1, 0, 0, 0xFFFFFFFF), .inset(0, -2, 0, 0, 0x00000024),
                                            .outer(0, 0, 0, 1, 0x000000FF), .outer(0, 4, 10, 0, 0x00000099)])
                        .equatable()
                    EndgameStarShape()
                        .fill(PublicColor.onLit)
                        .frame(width: iconSize, height: iconSize)
                }
                .shadow(color: EndgameStyle.litStarHalo, radius: 14)
                .shadow(color: palette.horizon.opacity(0.35), radius: 28)
            } else if isLit {
                ZStack {
                    PublicSurface.metalKey(shape: .rounded(EndgameStyle.ceremonyStarRadius)).equatable()
                    EndgameStarShape()
                        .fill(isFresh ? PublicColor.white : PublicColor.text)
                        .frame(width: iconSize, height: iconSize)
                }
                .shadow(color: isFresh ? PublicColor.white.opacity(0.16) : .clear, radius: 8)
            } else {
                ZStack {
                    PublicSurface(shape: .rounded(EndgameStyle.ceremonyStarRadius), paints: [.solid(PublicColor.recess)],
                                  shadows: [.inset(0, 1, 3, 0, 0x000000B3), .outer(0, 0, 0, 1, 0x000000FF),
                                            .outer(0, 0, 10, 0, 0xFFB40026)])
                        .equatable()
                    EndgameStarShape()
                        .fill(EndgameStyle.socketAmberInk)
                        .frame(width: iconSize, height: iconSize)
                }
            }
        }
        .frame(width: side, height: side)
        .scaleEffect(isPressed && !reduceMotion ? 0.86 : 1.0)
        .accessibilityHidden(true)
    }

    private func ceremonyCycleRail(activeBeat: EndgameAfterglowBeat, currentBossLit: Int) -> some View {
        let bosses = plan.bosses
        var totalLit = 0
        var bossPips: [[PipTone]] = []
        for boss in bosses {
            let key = EndgameAfterglowRecord.bossKey(boss.name)
            let existingLit: Int
            let freshThreshold: Int
            if key == activeBeat.id {
                existingLit = currentBossLit
                freshThreshold = activeBeat.previousStars
            } else if acknowledgedBeats.contains(key) {
                existingLit = boss.run?.stars ?? 0
                freshThreshold = existingLit
            } else if plan.isSealed(boss: boss.name) {
                existingLit = plan.baseline(for: boss.name)?.stars ?? 0
                freshThreshold = existingLit
            } else {
                existingLit = boss.run?.stars ?? 0
                freshThreshold = existingLit
            }
            totalLit += existingLit
            let tones: [PipTone] = (0..<EndgameStars.perBoss).map { idx in
                if idx < freshThreshold { return .existing }
                if idx < existingLit { return .fresh }
                return .pending
            }
            bossPips.append(tones)
        }
        return HStack(spacing: 10) {
            HStack(spacing: 9) {
                ForEach(Array(bossPips.enumerated()), id: \.offset) { _, group in
                    HStack(spacing: 3) {
                        ForEach(Array(group.enumerated()), id: \.offset) { _, tone in
                            pipView(tone)
                        }
                    }
                }
            }
            Text("\(totalLit) of \(AssaultCycle.maxStars)")
                .publicText(EndgameStyle.ceremonyRailLabel)
                .contentTransition(reduceMotion ? .opacity : .numericText())
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(totalLit) of \(AssaultCycle.maxStars) stars")
    }

    private enum PipTone {
        case existing, fresh, pending
    }

    @ViewBuilder
    private func pipView(_ tone: PipTone) -> some View {
        switch tone {
        case .existing:
            RoundedRectangle(cornerRadius: EndgameStyle.pipRadius)
                .fill(PublicColor.text)
                .frame(width: 14, height: 6)
        case .fresh:
            RoundedRectangle(cornerRadius: EndgameStyle.pipRadius)
                .fill(PublicColor.white)
                .frame(width: 14, height: 6)
                .shadow(color: EndgameStyle.litPipGlow, radius: 4)
        case .pending:
            RoundedRectangle(cornerRadius: EndgameStyle.pipRadius)
                .fill(EndgameStyle.socketAmberInk)
                .frame(width: 14, height: 6)
                .shadow(color: EndgameStyle.socketAmberHalo, radius: 4)
        }
    }

    private func nextBeatPeekCard(nextBeat: EndgameAfterglowBeat) -> some View {
        HStack(alignment: .top, spacing: 12) {
            EndgameBossStage(url: nextBeat.boss.art, name: nextBeat.boss.shortName,
                             weakness: nextBeat.boss.weaknesses.first,
                             mode: .thumbnail(radius: PublicRadius.well))
                .frame(width: 44, height: 44)
                .clipShape(.rect(cornerRadius: PublicRadius.well))
            VStack(alignment: .leading, spacing: 1) {
                Text("Next").publicText(EndgameStyle.ceremonyNextKicker)
                Text(nextBeat.boss.name).publicText(EndgameStyle.ceremonyNextTitle).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 2)
            VStack(alignment: .trailing, spacing: 1) {
                EndgameStars(lit: nextBeat.previousStars, size: 14, spacing: 4, amberUnlit: true)
                Text("sealed").publicText(EndgameStyle.muted)
            }
            .padding(.top, 2)
        }
        .padding(EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14))
        .frame(height: 96, alignment: .top)
        .publicSurface(.slab())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Next: \(nextBeat.boss.name), sealed")
    }

    @ViewBuilder
    private func stage3Body(height: CGFloat, companion: PublicCompanionState, remoteArt: Bool) -> some View {
        let triptychHeight = min(388, max(270, height * 0.45))
        let stickerURL = remoteArt ? companion.stickerURL(for: plan.spotlightAgentIDs, slot: .celebration) : nil
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                HStack(spacing: 3) {
                    ForEach(Array(plan.bosses.prefix(3).enumerated()), id: \.element.id) { idx, boss in
                        triptychPanel(boss: boss, revealed: idx < triptychRevealed)
                    }
                }
                .background(PublicColor.ground)
                .frame(height: triptychHeight)
                .clipped()

                LinearGradient(
                    stops: [
                        .init(color: PublicColor.ground.opacity(0.90), location: 0),
                        .init(color: PublicColor.ground.opacity(0.60), location: 0.45),
                        .init(color: PublicColor.ground.opacity(0), location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 100)
            }
            .frame(height: triptychHeight)

            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        EndgameChromaticStamp(text: "9 OF 9", size: 28, split: 2)
                            .scaleEffect(reduceMotion ? 1 : nineScale, anchor: .leading)
                            .opacity(nineStamped ? 1 : 0)
                        PublicFigure(EndgameFormat.number(displayCycleScore), style: EndgameStyle.ceremonyCycleScore)
                            .contentTransition(reduceMotion ? .opacity : .numericText(value: Double(displayCycleScore)))
                        if let change = plan.lastCycleChange {
                            let deltaColor = change < 0 ? PublicColor.down : PublicColor.up
                            Text("\(Text(EndgameFormat.signed(change)).foregroundStyle(deltaColor).fontWeight(.bold))  vs last cycle")
                                .publicText(EndgameStyle.sectionMeta.colored(PublicColor.muted))
                                .opacity(nineStamped ? 1 : 0)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if let stickerURL {
                        EndgameRiduSticker(url: stickerURL, size: 104)
                            .scaleEffect(stickerPopped || reduceMotion ? 1 : 0.6)
                            .rotationEffect(.degrees(stickerPopped || reduceMotion ? 0 : -8))
                            .opacity(stickerPopped ? 1 : 0)
                    }
                }

                trophyShelfSlab

                HStack(spacing: 10) {
                    Button { dismiss() } label: {
                        Text("Done")
                            .publicText(EndgameStyle.ceremonyButton, color: PublicColor.text)
                            .frame(width: 120, height: 50)
                            .publicSurface(.metalKey(shape: .capsule))
                    }
                    .buttonStyle(EndgamePressStyle())

                    Button {
                        let ref = EndgameCycleRef(.assault, plan.cycleID)
                        dismiss()
                        onShare(ref)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "square.and.arrow.up")
                                .fixedPublicFont(.symbol(15, .semibold))
                            Text("Share trophy card")
                                .publicText(EndgameStyle.ceremonyButton, color: PublicColor.onLit)
                        }
                        .foregroundStyle(PublicColor.onLit)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .publicSurface(.litKey(shape: .capsule))
                    }
                    .buttonStyle(EndgamePressStyle())
                }
                .padding(.top, 2)
            }
            .padding(EdgeInsets(top: 22, leading: 16, bottom: 20, trailing: 16))

            Spacer(minLength: 0)
        }
    }

    private func triptychPanel(boss: EndgameBossCard, revealed: Bool) -> some View {
        let palette = EndgameStagePalette.forAttribute(boss.weaknesses.first)
        return ZStack(alignment: .bottom) {
            EndgameBossStage(url: boss.art, name: boss.shortName, weakness: boss.weaknesses.first, mode: .triptych)
            VStack(spacing: 3) {
                if plan.isNewBest(boss: boss.name) {
                    Text("NEW BEST")
                        .publicText(EndgameStyle.newBestBadge)
                        .shadow(color: palette.horizon.opacity(0.8), radius: 4)
                }
                EndgameStars(lit: boss.run?.stars ?? 0, size: 14, spacing: 4)
                PublicFigure(EndgameFormat.number(boss.run?.score ?? 0), style: EndgameStyle.ceremonyTriptychScore)
                    .shadow(color: PublicColor.black.opacity(0.8), radius: 2, y: 1)
            }
            .padding(.bottom, 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .offset(y: revealed || reduceMotion ? 0 : 26)
        .opacity(revealed ? 1 : 0)
    }

    private var trophyShelfSlab: some View {
        let current = plan.shelfEntries.first
        let prior = Array(plan.shelfEntries.dropFirst().prefix(2))
        let spotlight = plan.spotlightBoss ?? plan.bosses.first
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Trophy shelf").publicText(EndgameStyle.starsToGo)
                Spacer(minLength: 8)
                Text("Kept on this phone").publicText(EndgameStyle.muted)
            }
            HStack(alignment: .bottom, spacing: 10) {
                if let current {
                    ZStack(alignment: .bottomLeading) {
                        EndgameBossStage(url: spotlight?.art, name: spotlight?.shortName ?? "Assault",
                                         weakness: spotlight?.weaknesses.first,
                                         mode: .thumbnail(radius: PublicRadius.well))
                        LinearGradient(colors: [PublicColor.black.opacity(0), PublicColor.black.opacity(0.92)],
                                       startPoint: .top, endPoint: .bottom)
                            .frame(height: 34)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                        EndgameChromaticStamp(text: "\(current.stars)/\(AssaultCycle.maxStars)", size: 15, split: 1)
                            .padding(EdgeInsets(top: 0, leading: 8, bottom: 6, trailing: 8))
                    }
                    .frame(width: 80, height: 98)
                    .clipShape(.rect(cornerRadius: PublicRadius.well))
                    .shadow(color: PublicColor.white.opacity(0.20), radius: 9)
                    .shadow(color: PublicColor.black.opacity(0.90), radius: 9, y: 6)
                    .offset(y: trophyMinted || reduceMotion ? 0 : -14)
                    .opacity(trophyMinted ? 1 : 0)
                }

                ForEach(prior) { entry in
                    VStack(alignment: .leading) {
                        Text("\(entry.stars)/\(AssaultCycle.maxStars)")
                            .publicText(EndgameStyle.ceremonyShelfTileMark)
                        Spacer(minLength: 4)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(EndgameFormat.number(entry.score))
                                .publicText(EndgameStyle.ceremonyShelfTileScore)
                            Text(format.shelfRange(entry.opens, entry.closes))
                                .publicText(EndgameStyle.ceremonyShelfTileDate)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                    .padding(8)
                    .frame(width: 80, height: 98, alignment: .leading)
                    .publicSurface(.metalKey(shape: .rounded(PublicRadius.well)))
                }

                Text(plan.shelfSummary)
                    .publicText(EndgameStyle.muted.colored(PublicColor.detail))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 2)
            }
        }
        .padding(EdgeInsets(top: 14, leading: 16, bottom: 16, trailing: 16))
        .publicSurface(.slab())
    }

    private func startCeremony() {
        #if DEBUG
        if let debugStage {
            applyDebugStage(debugStage)
            return
        }
        #endif
        if let initialBossName {
            let key = EndgameAfterglowRecord.bossKey(initialBossName)
            if let index = plan.beats.firstIndex(where: { $0.id == key }) {
                runBeat(index: index)
                return
            }
        }
        if !plan.beats.isEmpty {
            runBeat(index: 0)
        } else {
            runStage3()
        }
    }

    #if DEBUG
    private func applyDebugStage(_ debug: EndgameAfterglowDebugStage) {
        beatTask?.cancel()
        switch debug {
        case .stage2:
            if let first = plan.beats.first {
                stage = .beat(index: 0)
                beatPhase = .readyToAdvance
                stageLight = 1.0
                displayScore = first.newScore
                litStars = first.newStars
                stampVisible = true
                stampScale = 1.0
                stampSplit = 2
                showsNextPeek = plan.beats.count > 1
            } else {
                applyDebugStage(.stage3)
            }
        case .stage3:
            stage = .cycleComplete
            triptychRevealed = 3
            nineStamped = true
            nineScale = 1.0
            displayCycleScore = plan.finalCycleScore
            stickerPopped = true
            trophyMinted = true
        }
    }
    #endif

    private func runBeat(index: Int) {
        guard plan.beats.indices.contains(index) else {
            if plan.includesCycleComplete {
                runStage3()
            } else {
                dismiss()
            }
            return
        }
        let beat = plan.beats[index]
        beatTask?.cancel()
        stage = .beat(index: index)
        beatPhase = .entering
        stageLight = reduceMotion ? 1.0 : 0.6
        displayScore = beat.previousScore
        litStars = beat.previousStars
        pulsingStarIndex = nil
        stampVisible = false
        stampScale = reduceMotion ? 1.0 : 1.25
        stampSplit = reduceMotion ? 2 : 6
        showsNextPeek = false
        liftPulse += 1

        beatTask = Task {
            withAnimation(reduceMotion ? PublicMotion.afterglowStageReducedFade : PublicMotion.afterglowStage) {
                stageLight = 1.0
            }
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 250 : 420))
            guard !Task.isCancelled else { return }

            beatPhase = .rolling
            withAnimation(reduceMotion ? PublicMotion.afterglowReducedFade : PublicMotion.afterglowRoll) {
                displayScore = beat.newScore
            }
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 200 : 680))
            guard !Task.isCancelled else { return }

            beatPhase = .stars
            let firstNewStar = max(0, beat.previousStars)
            if firstNewStar < beat.newStars {
                for starIdx in firstNewStar..<beat.newStars {
                    guard !Task.isCancelled else { return }
                    if !reduceMotion {
                        withAnimation(PublicMotion.afterglowStamp) {
                            pulsingStarIndex = starIdx
                        }
                        try? await Task.sleep(for: .milliseconds(55))
                        guard !Task.isCancelled else { return }
                    }
                    withAnimation(reduceMotion ? PublicMotion.afterglowReducedFade : PublicMotion.afterglowStamp) {
                        pulsingStarIndex = nil
                        litStars = starIdx + 1
                    }
                    starPulse += 1
                    try? await Task.sleep(for: .milliseconds(160))
                }
            }
            guard !Task.isCancelled else { return }

            beatPhase = .stamped
            withAnimation(reduceMotion ? PublicMotion.afterglowReducedFade : PublicMotion.afterglowStamp) {
                stampVisible = true
                stampScale = 1.0
                stampSplit = 2
            }
            if beat.isNewBest {
                successPulse += 1
            }
            persistBeat(beat)

            try? await Task.sleep(for: .milliseconds(reduceMotion ? 350 : 700))
            guard !Task.isCancelled else { return }

            beatPhase = .readyToAdvance
            if plan.beats.indices.contains(index + 1) {
                withAnimation(reduceMotion ? PublicMotion.afterglowReducedFade : PublicMotion.afterglowStage) {
                    showsNextPeek = true
                }
            }
            let autoDelay = beat.isNewBest ? 800 : 900
            try? await Task.sleep(for: .milliseconds(autoDelay))
            guard !Task.isCancelled else { return }
            if plan.beats.indices.contains(index + 1) || plan.includesCycleComplete {
                advanceFromBeat(index: index)
            }
        }
    }

    private func handleStage2Tap(beat: EndgameAfterglowBeat, index: Int) {
        if beatPhase != .readyToAdvance {
            beatTask?.cancel()
            withAnimation(reduceMotion ? PublicMotion.afterglowReducedFade : PublicMotion.afterglowStamp) {
                stageLight = 1.0
                displayScore = beat.newScore
                litStars = beat.newStars
                pulsingStarIndex = nil
                stampVisible = true
                stampScale = 1.0
                stampSplit = 2
                showsNextPeek = plan.beats.indices.contains(index + 1)
                beatPhase = .readyToAdvance
            }
            if beat.isNewBest {
                successPulse += 1
            } else if beat.newStars > beat.previousStars {
                starPulse += 1
            }
            persistBeat(beat)
        } else {
            advanceFromBeat(index: index)
        }
    }

    private func advanceFromBeat(index: Int) {
        beatTask?.cancel()
        let nextIndex = index + 1
        if plan.beats.indices.contains(nextIndex) {
            runBeat(index: nextIndex)
        } else if plan.includesCycleComplete {
            runStage3()
        } else {
            dismiss()
        }
    }

    private func runStage3() {
        beatTask?.cancel()
        stage = .cycleComplete
        triptychRevealed = 0
        nineStamped = false
        nineScale = reduceMotion ? 1.0 : 1.25
        displayCycleScore = plan.baselineCycleScore
        stickerPopped = false
        trophyMinted = false

        beatTask = Task {
            for panel in 1...3 {
                guard !Task.isCancelled else { return }
                withAnimation(reduceMotion ? PublicMotion.afterglowReducedFade : PublicMotion.afterglowStage) {
                    triptychRevealed = panel
                }
                if panel == 3 {
                    starPulse += 1
                }
                try? await Task.sleep(for: .milliseconds(reduceMotion ? 80 : 60))
            }
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 160 : 420))
            guard !Task.isCancelled else { return }

            withAnimation(reduceMotion ? PublicMotion.afterglowReducedFade : PublicMotion.afterglowStamp) {
                nineStamped = true
                nineScale = 1.0
            }
            withAnimation(reduceMotion ? PublicMotion.afterglowReducedFade : PublicMotion.afterglowRoll) {
                displayCycleScore = plan.finalCycleScore
            }
            successPulse += 1
            persistCycleComplete()

            try? await Task.sleep(for: .milliseconds(reduceMotion ? 220 : 600))
            guard !Task.isCancelled else { return }

            withAnimation(reduceMotion ? PublicMotion.afterglowReducedFade : PublicMotion.afterglowSticker) {
                stickerPopped = true
            }

            try? await Task.sleep(for: .milliseconds(reduceMotion ? 220 : 600))
            guard !Task.isCancelled else { return }

            withAnimation(reduceMotion ? PublicMotion.afterglowReducedFade : PublicMotion.afterglowStage) {
                trophyMinted = true
            }
            trophyPulse += 1
        }
    }

    private func persistBeat(_ beat: EndgameAfterglowBeat) {
        guard acknowledgedBeats.insert(beat.id).inserted else { return }
        Task {
            await station.acknowledgeAssaultBeat(
                boss: beat.boss.name,
                stars: beat.newStars,
                score: beat.newScore,
                isNewBest: beat.isNewBest,
                deltaScore: beat.deltaScore,
                cycleID: plan.cycleID
            )
        }
    }

    private func persistCycleComplete() {
        guard !cycleAcknowledged else { return }
        cycleAcknowledged = true
        Task {
            await station.acknowledgeAssaultCycleComplete(cycleID: plan.cycleID)
        }
    }
}
