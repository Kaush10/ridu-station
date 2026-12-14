import CoreGraphics
import StationCore
import StationDesignKit
import SwiftUI

struct EventsCodesSheet: View {
    #if DEBUG || TESTFLIGHT
    var replay: CeremonyLabRedeemReplay? = nil
    @State private var replayRequested = false
    #endif
    #if DEBUG
    @Environment(PublicNavigation.self) private var navigation
    #endif
    @Environment(PublicStation.self) private var station
    @Environment(EventsRedeemQueue.self) private var queue
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @State private var adding = false
    @State private var entry = ""
    @State private var added: [CodeRedemption.Code] = []
    @State private var showsAccount = false
    @State private var holdProgress: Double = 0
    @State private var afterglowShown = false
    @State private var stickerPopped = false
    @State private var afterglowSticker: (url: URL, image: CGImage)?

    private var isReplaying: Bool {
        #if DEBUG || TESTFLIGHT
        replay != nil
        #else
        false
        #endif
    }

    private var inputs: PublicInputs {
        #if DEBUG || TESTFLIGHT
        if let replay { return replay.inputs }
        #endif
        return station.inputs
    }

    private var board: EventsBoard {
        #if DEBUG || TESTFLIGHT
        if let replay { return EventsBoard(replay.inputs) }
        #endif
        return station.eventsBoard
    }

    var body: some View {
        let board = self.board
        #if DEBUG || TESTFLIGHT
        let codes = replay?.codes ?? board.codes
        #else
        let codes = board.codes
        #endif
        let format = EventsFormat(region: inputs.region)
        let stampDate = format.dayCaps(inputs.now)
        let mine = addedCodes(inputs, catalog: codes)
        let activeStage = resolvedStage(codes: codes, version: board.version?.number)

        StationDrawer(.heroPeek, prefersFull: activeStage.prefersFull) {
            VStack(alignment: .leading, spacing: 14) {
                switch activeStage {
                case .sealed(let model, let breaking):
                    stage1Sealed(model: model, breaking: breaking, board: board, codes: codes,
                                 mine: mine, now: inputs.now, format: format)
                case .conveyor(let conveyor, let halted):
                    stage2Conveyor(conveyor: conveyor, stampDate: stampDate, halted: halted, codes: codes)
                case .afterglow(let afterglow):
                    stage3Afterglow(afterglow: afterglow, stampDate: stampDate)
                case .empty:
                    emptyState(codes: codes, mine: mine, now: inputs.now, format: format)
                }
            }
        }
        .alert("Redeem a code", isPresented: $adding) {
            TextField("Code", text: $entry)
                #if os(iOS)
                .textInputAutocapitalization(.characters)
                #endif
                .autocorrectionDisabled()
            Button("Redeem") { redeemSingle(entry) }
            Button("Cancel", role: .cancel) { entry = "" }
        } message: {
            Text("HoYoLAB sends its rewards to \(EventsFormat.uidLine(codes.uid, region: codes.region)).")
        }
        .sheet(isPresented: $showsAccount) { AccountSignInSheet() }
        .sensoryFeedback(PublicHaptics.ceremonyStamp, trigger: queue.stampPulse)
        .sensoryFeedback(PublicHaptics.ceremonySkipped, trigger: queue.skippedPulse)
        .sensoryFeedback(PublicHaptics.selection, trigger: queue.cooldownWarnPulse)
        .sensoryFeedback(PublicHaptics.success, trigger: queue.payoffSuccessPulse)
        .sensoryFeedback(PublicHaptics.warning, trigger: queue.payoffWarningPulse)
        #if DEBUG
        .onAppear { applyDebugCeremonyIfNeeded(board: board, now: inputs.now) }
        .onChange(of: inputs.catalog.generatedAt) { _, _ in
            applyDebugCeremonyIfNeeded(board: self.board, now: inputs.now)
        }
        #endif
        .onDisappear {
            holdProgress = 0
            if !queue.isRunning, let stage = queue.ceremony?.stage {
                switch stage {
                case .afterglow, .halted: queue.clearCeremony()
                default: break
                }
            }
        }
        #if DEBUG || TESTFLIGHT
        .task(id: replayRequested) {
            if let replay, replayRequested {
                await replay.run(on: queue, reduceMotion: reduceMotion)
            }
        }
        #endif
        .task(id: inputs.companion.stickerURL(for: .codesAfterglow)) {
            await prefetchAfterglowSticker()
        }
    }

    private enum DisplayStage {
        case sealed(EventsCeremony, breaking: Bool)
        case conveyor(EventsCeremony.ConveyorState, halted: Bool)
        case afterglow(EventsCeremony.AfterglowState)
        case empty

        var prefersFull: Bool {
            switch self {
            case .conveyor, .afterglow: true
            case .sealed, .empty: false
            }
        }
    }

    private func resolvedStage(codes: EventsBoard.Codes, version: String?) -> DisplayStage {
        if let ceremony = queue.ceremony {
            switch ceremony.stage {
            case .sealed:
                return .sealed(ceremony, breaking: false)
            case .breakingSeal:
                return .sealed(ceremony, breaking: true)
            case .conveyor(let conveyor):
                return .conveyor(conveyor, halted: false)
            case .afterglow(let afterglow):
                return .afterglow(afterglow)
            case .halted(let conveyor):
                return .conveyor(conveyor, halted: true)
            }
        }
        if !codes.waiting.isEmpty {
            return .sealed(EventsCeremony.begin(codes: codes.waiting, version: version), breaking: false)
        }
        return .empty
    }

    @ViewBuilder
    private func stage1Sealed(model: EventsCeremony, breaking: Bool, board: EventsBoard,
                              codes: EventsBoard.Codes, mine: [EventsBoard.Code],
                              now: Date, format: EventsFormat) -> some View {
        let totalPolychromes = model.tickets.map(\.polychromes).reduce(0, +)
        let bonusCount = Set(model.tickets.flatMap(\.rewards).filter { $0.polychromes == 0 }.map(\.name)).count
        let count = model.tickets.count
        let versionArt = EventsArt.version(board)
        let liveKicker = board.version.map { "FROM THE v\($0.number) SPECIAL PROGRAM" } ?? "FROM THE PUBLIC CODES LIST"
        let redeemTitle = count == 1 ? "Hold to redeem" : "Hold to redeem all \(count)"
        #if DEBUG || TESTFLIGHT
        let kicker = isReplaying ? "CEREMONY LAB" : liveKicker
        let holdTitle = isReplaying ? "Hold to replay" : redeemTitle
        let destination = isReplaying ? "Offline replay" : EventsFormat.uidLine(codes.uid, region: codes.region)
        #else
        let kicker = liveKicker
        let holdTitle = redeemTitle
        let destination = EventsFormat.uidLine(codes.uid, region: codes.region)
        #endif

        VStack(spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                CRTArt(inputs.remoteArt ? versionArt : nil, focus: UnitPoint(x: 0.5, y: 0.25), radius: 18, depth: .card)
                    .frame(maxWidth: .infinity)
                    .frame(height: 112)
                LinearGradient(colors: [EventsStyle.scrimDark.opacity(0), PublicColor.black.opacity(0.75)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 54)
                    .clipShape(.rect(cornerRadius: 18))
                    .allowsHitTesting(false)
                Text(kicker)
                    .publicText(EventsStyle.posterKicker)
                    .publicGlow(PublicColor.black.opacity(0.8), radius: 3, y: 1)
                    .padding(.leading, 14)
                    .padding(.bottom, 10)
                    .lineLimit(1)
            }
            .overlay(alignment: .topTrailing) {
                if !isReplaying, !breaking, codes.canRedeem {
                    StationHeroAction {
                        Button { adding = true } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "plus").fixedPublicFont(.symbol(12, .bold))
                                Text("Code").publicText(PublicTextStyle(13, .semibold, color: PublicColor.white, maxScale: 1.15))
                            }
                            .foregroundStyle(PublicColor.white)
                            .padding(.horizontal, 10)
                            .frame(height: 34)
                            .publicHitOutset(vertical: 5)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Add a code")
                    }
                    .padding(10)
                }
            }
            .frame(height: 112)
            .padding(.bottom, 22)

            EventsSealedEnvelopeView(tickets: model.tickets, holdProgress: holdProgress, breaking: breaking)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 18)

            VStack(spacing: 4) {
                HStack(spacing: 10) {
                    PolychromeGlyph().frame(width: 34, height: 34)
                    Text(EventsFormat.number(totalPolychromes))
                        .publicText(EventsStyle.ceremonyTallySealed)
                }
                Text(stage1Subtitle(bonusCount: bonusCount))
                    .publicText(PublicTextStyle(14, color: PublicColor.detail))
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 26)

            if codes.canRedeem {
                VStack(spacing: 10) {
                    EventsHoldToRedeemKey(
                        title: holdTitle,
                        progress: $holdProgress,
                        enabled: !breaking && !queue.isRunning
                    ) {
                        #if DEBUG || TESTFLIGHT
                        if isReplaying {
                            replayRequested = true
                            return
                        }
                        #endif
                        let waiting = codes.waiting
                        let version = board.version?.number
                        Task {
                            await queue.runCeremony(codes: waiting, version: version, with: station,
                                                    reduceMotion: reduceMotion)
                        }
                    }
                    Text("\(destination) · about \(EventsCeremony.estimatedSeconds(for: count)) s")
                        .publicText(EventsStyle.note)
                        .multilineTextAlignment(.center)
                }
            } else {
                EventsRedeemBay(codes: codes, place: .sheet) { showsAccount = true }
            }
        }
        .stationHero()
        .padding(.bottom, 32)

        if !mine.isEmpty || !codes.redeemed.isEmpty || !codes.expired.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                if !mine.isEmpty {
                    sectionHeader("Added by you", count: nil)
                    codeRowsWell(mine, now: now, format: format)
                }
                historySections(codes: codes, now: now, format: format)
            }
        }
    }

    @ViewBuilder
    private func stage2Conveyor(conveyor: EventsCeremony.ConveyorState, stampDate: String,
                                halted: Bool, codes: EventsBoard.Codes) -> some View {
        let tallyAnimation = PublicMotion.unlessReduced(PublicMotion.ceremonyTally, reduceMotion)
        let current = conveyor.currentTicket
        let leanAngle: Double = if reduceMotion {
            0
        } else if case .cooldown = conveyor.subphase {
            conveyor.cooldownProgress * 4.0
        } else {
            0
        }

        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    PolychromeGlyph()
                        .frame(width: 30, height: 30)
                        .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 4 }
                    Text(EventsFormat.number(conveyor.redeemedPolychromes))
                        .publicText(EventsStyle.ceremonyTallyLive)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .contentTransition(reduceMotion ? .identity : .numericText())
                        .animation(tallyAnimation, value: conveyor.redeemedPolychromes)
                    Text("of \(EventsFormat.number(conveyor.eligibleTotalPolychromes))")
                        .publicText(EventsStyle.ceremonyTallyOf)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .contentTransition(reduceMotion ? .identity : .numericText())
                        .animation(tallyAnimation, value: conveyor.eligibleTotalPolychromes)
                }
                Spacer(minLength: 8)
                EventsCeremonyBulbsView(bulbs: conveyor.bulbStates)
            }
            .padding(.top, 4)
            .padding(.bottom, 50)

            GeometryReader { box in
                let centerX = (box.size.width - 286) / 2
                let topY: CGFloat = 38
                ZStack(alignment: .topLeading) {
                    if !reduceMotion, let previous = conveyor.previousTicket {
                        EventsCeremonyTicketView(
                            ticket: previous,
                            appearance: previous.outcome.isSkipped ? .unlitMetal : .lit,
                            stampDate: stampDate
                        )
                        .rotationEffect(.degrees(-2))
                        .offset(x: centerX - 302, y: topY)
                        .allowsHitTesting(false)
                    }

                    if !reduceMotion, let next = conveyor.nextTicket {
                        EventsCeremonyTicketView(
                            ticket: next,
                            appearance: .waitingPeek,
                            stampDate: stampDate
                        )
                        .rotationEffect(.degrees(3))
                        .offset(x: centerX + 306, y: topY)
                        .allowsHitTesting(false)
                    }

                    if let current {
                        EventsCeremonyTicketView(
                            ticket: current,
                            appearance: currentAppearance(for: current, conveyor: conveyor),
                            stampDate: stampDate,
                            animateStamp: queue.isRunning && (current.outcome.isAccepted || current.outcome.isSkipped)
                        )
                        .id(current.id)
                        .rotationEffect(.degrees(leanAngle))
                        .animation(reduceMotion ? nil : PublicMotion.ceremonySnap, value: conveyor.isWaitingCooldown)
                        .overlay(alignment: .topTrailing) {
                            if conveyor.isAlreadyUsedOrExpired {
                                RiduStrollStickerView(role: .codesAlreadyUsed, size: 80,
                                                      companion: inputs.companion, remoteArt: inputs.remoteArt)
                                    .offset(x: 10, y: -38)
                            }
                        }
                        .offset(x: centerX, y: topY)
                        .transition(.opacity)
                    }
                }
            }
            .frame(height: 224)
            .padding(.horizontal, -PublicMetric.gutter)
            .clipped()
            .animation(reduceMotion ? PublicMotion.ceremonyReducedFade : PublicMotion.ceremonySealBreak,
                       value: conveyor.currentIndex)
            .padding(.bottom, 22)

            VStack(spacing: 5) {
                HStack(spacing: 8) {
                    statusDot(for: conveyor)
                    Text(statusTitle(for: conveyor))
                        .publicText(EventsStyle.ceremonyStatusTitle)
                        .multilineTextAlignment(.center)
                }
                Text(statusSubtitle(for: conveyor))
                    .publicText(PublicType.detail)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 96)

            if halted {
                VStack(spacing: 10) {
                    if needsSignIn(conveyor) {
                        Button("Sign in to HoYoLAB") { showsAccount = true }
                            .buttonStyle(EventsKeyStyle(kind: .metal, height: 50, label: EventsStyle.sheetKey))
                    }
                    Button("Done") {
                        queue.clearCeremony()
                        dismiss()
                    }
                    .buttonStyle(EventsKeyStyle(kind: .lit, height: 56, label: EventsStyle.bigKey))
                }
            } else {
                cooldownBay(for: conveyor)
            }
        }
    }

    @ViewBuilder
    private func stage3Afterglow(afterglow: EventsCeremony.AfterglowState, stampDate: String) -> some View {
        let walletPolychromes = inputs.archive.plans.planner(of: inputs.uid).wallet?.polychromes
        let shownTickets = Array(afterglow.tickets.prefix(3))
        let fanCenterOffset: CGFloat = 20

        VStack(spacing: 0) {
            if !isReplaying {
                HStack {
                    Spacer(minLength: 0)
                    StationHeroAction {
                        ShareLink(item: shareItem(afterglow, stampDate: stampDate),
                                  preview: SharePreview("\(EventsFormat.number(afterglow.totalPolychromes)) Polychromes")) {
                            Image(systemName: "square.and.arrow.up")
                                .fixedPublicFont(.symbol(14, .semibold))
                                .foregroundStyle(PublicColor.white)
                                .frame(width: 34, height: 34)
                                .publicHitOutset(horizontal: 5, vertical: 5)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Share keepsake")
                    }
                }
                .padding(.bottom, 4)
            }

            VStack(spacing: 2) {
                HStack(spacing: 10) {
                    PolychromeGlyph().frame(width: 44, height: 44)
                    Text(EventsFormat.number(afterglow.totalPolychromes))
                        .publicText(EventsStyle.ceremonyTallyAfterglow)
                        .publicGlow(PublicColor.white.opacity(0.15), radius: 18)
                }
                .scaleEffect(afterglowShown || reduceMotion ? 1 : 0.92)
                .animation(reduceMotion ? nil : PublicMotion.ceremonySealBreak, value: afterglowShown)

                Text(isReplaying ? "Polychromes in this replay" : "Polychromes sent to your in-game Mail")
                    .publicText(PublicTextStyle(14, color: PublicColor.figureDim))
                    .multilineTextAlignment(.center)

                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("≈\(afterglow.formattedPulls) pulls")
                        .publicText(EventsStyle.ceremonyPulls)
                    Text("at 160 each")
                        .publicText(EventsStyle.ceremonyPullsUnit)
                }
                .padding(.top, 6)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 4)
            .padding(.bottom, 22)

            ZStack(alignment: .topLeading) {
                if shownTickets.count >= 2 {
                    EventsCeremonyTicketView(ticket: shownTickets[1], appearance: .lit, stampDate: stampDate)
                        .rotationEffect(.degrees(reduceMotion ? 0 : -7), anchor: .topLeading)
                        .offset(x: fanCenterOffset - 10, y: 20)
                }
                if shownTickets.count >= 3 {
                    EventsCeremonyTicketView(ticket: shownTickets[2], appearance: .lit, stampDate: stampDate)
                        .rotationEffect(.degrees(reduceMotion ? 0 : 6), anchor: .topLeading)
                        .offset(x: fanCenterOffset + 24, y: 24)
                }
                if let first = shownTickets.first {
                    EventsCeremonyTicketView(ticket: first, appearance: .lit, stampDate: stampDate)
                        .rotationEffect(.degrees(reduceMotion ? 0 : -1), anchor: .topLeading)
                        .offset(x: fanCenterOffset + 6, y: 46)
                }
                RiduStrollStickerView(role: .codesAfterglow, size: 88,
                                      companion: inputs.companion, remoteArt: inputs.remoteArt)
                    .scaleEffect(stickerPopped || reduceMotion ? 1 : 0.45)
                    .opacity(stickerPopped || reduceMotion ? 1 : 0)
                    .animation(reduceMotion ? nil : PublicMotion.ceremonySticker, value: stickerPopped)
                    .offset(x: 244, y: -4)
            }
            .frame(width: 340, height: 232, alignment: .topLeading)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 20)

            if !afterglow.bonusItems.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(isReplaying ? "BONUS REWARDS IN THIS REPLAY" : "ALSO IN MAIL")
                        .publicText(EventsStyle.nextUpKicker)
                        .padding(.bottom, 2)
                    ForEach(afterglow.bonusItems) { item in
                        HStack {
                            Text(item.name).publicText(EventsStyle.ceremonyBonusName)
                            Spacer(minLength: 8)
                            if let count = item.count {
                                Text(EventsFormat.number(count))
                                    .publicText(EventsStyle.ceremonyBonusCount)
                            }
                        }
                    }
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 22)
            }

            if !isReplaying, afterglow.totalPolychromes > 0 {
                VStack(spacing: 8) {
                    Button {
                        Task { await queue.addAfterglowToPlanner(with: station) }
                    } label: {
                        HStack(spacing: 8) {
                            if queue.isSavingReward {
                                EventsSpinner(color: PublicColor.text)
                            } else {
                                Image(systemName: afterglow.addedToPlanner ? "checkmark" : "plus")
                                    .foregroundStyle(afterglow.addedToPlanner ? PublicColor.up : PublicColor.text)
                            }
                            Text(afterglow.addedToPlanner
                                 ? "Added \(EventsFormat.number(afterglow.totalPolychromes)) to Pull Planner"
                                 : "Add \(EventsFormat.number(afterglow.totalPolychromes)) to Pull Planner")
                        }
                    }
                    .buttonStyle(EventsKeyStyle(kind: .metal, height: 50, label: EventsStyle.sheetKey))
                    .disabled(afterglow.addedToPlanner || queue.isSavingReward)
                    .sensoryFeedback(PublicHaptics.success, trigger: afterglow.addedToPlanner) { _, now in now }
                    .sensoryFeedback(PublicHaptics.failure, trigger: queue.plannerFailurePulse)

                    Text(plannerCaption(added: afterglow.addedToPlanner, walletPolychromes: walletPolychromes))
                        .publicText(EventsStyle.note)
                        .multilineTextAlignment(.center)
                }
                .padding(.bottom, 14)
            }

            Button("Done") {
                queue.clearCeremony()
                dismiss()
            }
            .buttonStyle(EventsKeyStyle(kind: .lit, height: 56, label: EventsStyle.bigKey))
        }
        .onAppear {
            afterglowShown = true
            #if DEBUG
            if replay == nil, navigation.extras(of: .events)["ceremony"] == EventsCeremonyDebugStage.afterglow.rawValue {
                stickerPopped = true
                return
            }
            #endif
            if reduceMotion {
                stickerPopped = true
            } else {
                stickerPopped = false
                Task {
                    try? await Task.sleep(for: .milliseconds(380))
                    stickerPopped = true
                }
            }
        }
    }

    @ViewBuilder
    private func emptyState(codes: EventsBoard.Codes, mine: [EventsBoard.Code],
                            now: Date, format: EventsFormat) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            StationDrawerHeader("Redemption codes") {
                if !isReplaying, codes.canRedeem {
                    MetalKey("+ Code", compact: true) { adding = true }
                        .accessibilityLabel("Add a code")
                }
            }
            if !mine.isEmpty {
                sectionHeader("New", count: nil)
                codeRowsWell(mine, now: now, format: format)
            } else {
                Text("No new codes. New ones show here when the public list adds them.")
                    .publicText(EventsStyle.summary)
                    .padding(.horizontal, 4)
            }
        }
        .stationHero()
        VStack(alignment: .leading, spacing: 10) {
            historySections(codes: codes, now: now, format: format)
        }
    }

    @ViewBuilder
    private func historySections(codes: EventsBoard.Codes, now: Date, format: EventsFormat) -> some View {
        if !codes.redeemed.isEmpty {
            sectionHeader("Redeemed", count: nil).padding(.top, 8)
            historyWell(codes.redeemed, now: now, format: format)
        }
        if !codes.expired.isEmpty {
            sectionHeader("Expired", count: "\(codes.expired.count)").padding(.top, 8)
            historyWell(codes.expired, now: now, format: format)
        }
        Text("From the public codes list · checked \(checked(codes.checkedAt, now: now, format: format))")
            .publicText(EventsStyle.footnote)
            .frame(maxWidth: .infinity)
            .padding(.top, 6)
    }

    private func codeRowsWell(_ list: [EventsBoard.Code], now: Date, format: EventsFormat) -> some View {
        PublicWell(padding: EdgeInsets(top: 0, leading: 14, bottom: 0, trailing: 12), radius: 16) {
            VStack(spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element.id) { index, code in
                    if index > 0 { EventsHairline() }
                    let line = EventsCodeLine(code, now: now, format: format, queued: queue.isQueued(code.code))
                    EventsCodeRow(code: code, line: line, place: .sheet) { showsAccount = true }
                        .contentShape(Rectangle())
                        .onTapGesture { if line.needsAccount { showsAccount = true } }
                }
            }
        }
    }

    private func historyWell(_ codes: [EventsBoard.Code], now: Date, format: EventsFormat) -> some View {
        PublicWell(padding: EdgeInsets(top: 0, leading: 14, bottom: 0, trailing: 14), radius: 16) {
            VStack(spacing: 0) {
                ForEach(Array(codes.enumerated()), id: \.element.id) { index, code in
                    if index > 0 { EventsHairline() }
                    EventsHistoryRow(line: EventsCodeLine(code, now: now, format: format))
                }
            }
        }
    }

    private func sectionHeader(_ title: String, count: String?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).publicText(EventsStyle.groupTitle).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let count { Text(count).publicText(EventsStyle.groupCount).contentTransition(.numericText()) }
        }
        .padding(.horizontal, 4)
    }

    @ViewBuilder
    private func cooldownBay(for conveyor: EventsCeremony.ConveyorState) -> some View {
        let bay: EventsCooldownLCD = switch conveyor.subphase {
        case .payoff:
            EventsCooldownLCD(
                kicker: "ALL SENT",
                valueText: "\(conveyor.acceptedCount)/\(conveyor.tickets.count)",
                unitSuffix: nil,
                remainingFraction: 1,
                footnote: nil
            )
        case .cooldown(let remaining, let total):
            EventsCooldownLCD(
                kicker: "NEXT CODE IN",
                valueText: formattedSeconds(remaining),
                unitSuffix: "S",
                remainingFraction: total > 0 ? remaining / total : 0,
                footnote: "HoYoVerse spaces codes 5.5 s apart"
            )
        case .sending, .stamped:
            EventsCooldownLCD(
                kicker: "NEXT CODE IN",
                valueText: formattedSeconds(EventsCeremony.defaultCooldown),
                unitSuffix: "S",
                remainingFraction: 1,
                footnote: "HoYoVerse spaces codes 5.5 s apart"
            )
        }
        bay.overlay(alignment: .topTrailing) {
            if conveyor.isWaitingCooldown {
                RiduStrollStickerView(role: .codesWaiting, size: 84,
                                      companion: inputs.companion, remoteArt: inputs.remoteArt)
                    .offset(x: -10, y: -82)
            }
        }
    }

    private func currentAppearance(for ticket: EventsCeremony.Ticket,
                                   conveyor: EventsCeremony.ConveyorState) -> EventsCeremonyTicketView.Appearance {
        if ticket.outcome.isSkipped { return .unlitMetal }
        if conveyor.isWaitingCooldown { return .warming }
        return .lit
    }

    private func statusDot(for conveyor: EventsCeremony.ConveyorState) -> some View {
        let color: Color
        let glow: Bool
        if case .cooldown = conveyor.subphase {
            color = PublicColor.text
            glow = false
        } else if case .sending = conveyor.subphase {
            color = PublicColor.text
            glow = false
        } else if let outcome = conveyor.currentTicket?.outcome {
            if outcome.isAccepted {
                color = PublicColor.up
                glow = true
            } else if outcome.isSkipped {
                color = PublicColor.muted
                glow = false
            } else {
                color = PublicColor.amber
                glow = false
            }
        } else {
            color = PublicColor.muted
            glow = false
        }
        return Circle()
            .fill(color)
            .frame(width: 8, height: 8)
            .publicCastShadow(glow ? PublicColor.up.opacity(0.6) : .clear, radius: 5, shape: .capsule)
            .accessibilityHidden(true)
    }

    private func statusTitle(for conveyor: EventsCeremony.ConveyorState) -> String {
        guard let ticket = conveyor.currentTicket else { return "Redeeming codes" }
        switch conveyor.subphase {
        case .cooldown:
            return "\(ticket.code) up next"
        case .sending:
            return "Sending \(ticket.code)…"
        case .stamped, .payoff:
            switch ticket.outcome {
            case .accepted: return "\(ticket.code) accepted"
            case .alreadyUsed: return "\(ticket.code) was already used"
            case .expired: return "\(ticket.code) expired"
            case .invalid: return "\(ticket.code) wasn't recognized"
            case .ineligible: return "\(ticket.code) isn't eligible"
            case .rateLimited: return "HoYoLAB asked for a moment"
            case .captchaRequired: return "HoYoLAB asked for a captcha"
            case .sessionExpired: return "HoYoLAB signed out"
            case .failed: return "Couldn't send \(ticket.code)"
            case .sending: return "Sending \(ticket.code)…"
            case .pending: return "\(ticket.code) ready"
            }
        }
    }

    private func statusSubtitle(for conveyor: EventsCeremony.ConveyorState) -> String {
        switch conveyor.subphase {
        case .cooldown:
            return "Sends itself when the timer empties"
        case .sending:
            return "Talking to HoYoLAB"
        case .payoff:
            let accepted = conveyor.acceptedCount
            if accepted == conveyor.tickets.count {
                return "All \(accepted) are on their way to your in-game Mail"
            }
            return "\(accepted) \(accepted == 1 ? "code is" : "codes are") on its way to your in-game Mail"
        case .stamped:
            guard let outcome = conveyor.currentTicket?.outcome else { return "" }
            switch outcome {
            case .accepted: return "On its way to your in-game Mail"
            case .alreadyUsed: return "This account redeemed it earlier"
            case .expired: return "HoYoLAB says this code has ended"
            case .invalid: return "HoYoLAB doesn't recognize this code"
            case .ineligible: return "This UID can't claim this code yet"
            case .rateLimited: return "Try remaining codes again shortly"
            case .captchaRequired: return "Verify in HoYoLAB and try again"
            case .sessionExpired: return "Sign in to HoYoLAB again to continue"
            case .failed(.offline): return "No connection · try again"
            case .failed(.maintenance): return "HoYoLAB is down for maintenance"
            case .failed: return "Didn't go through · try again"
            case .sending, .pending: return ""
            }
        }
    }

    private func needsSignIn(_ conveyor: EventsCeremony.ConveyorState) -> Bool {
        conveyor.tickets.contains { ticket in
            if case .sessionExpired = ticket.outcome { true } else { false }
        }
    }

    private func stage1Subtitle(bonusCount: Int) -> String {
        if bonusCount > 0 {
            return "Polychromes, plus \(bonusCount) bonus \(bonusCount == 1 ? "item" : "items")"
        }
        return "Polychromes sent to your in-game Mail"
    }

    private func plannerCaption(added: Bool, walletPolychromes: Int?) -> String {
        if added {
            if let walletPolychromes {
                return "Pull Planner updated to \(EventsFormat.number(walletPolychromes))"
            }
            return "Added to Pull Planner"
        }
        if let walletPolychromes {
            return "Pull Planner shows \(EventsFormat.number(walletPolychromes)) until you add it"
        }
        return "Pull Planner isn't updated until you add it"
    }

    private func formattedSeconds(_ interval: TimeInterval) -> String {
        let clamped = max(0, interval)
        return clamped.formatted(.number.precision(.fractionLength(1)).locale(EventsFormat.locale))
    }

    private func addedCodes(_ inputs: PublicInputs, catalog codes: EventsBoard.Codes) -> [EventsBoard.Code] {
        let listed = Set((codes.new + codes.redeemed + codes.expired).map(\.code))
        return added.filter { !listed.contains($0.rawValue) }.map { code in
            EventsBoard.Code(code: code.rawValue, rewards: [], expires: nil, status: .new(inputs.redemption(of: code)))
        }
    }

    private func redeemSingle(_ text: String) {
        entry = ""
        guard !isReplaying, let code = CodeRedemption.Code(rawValue: text) else { return }
        if !added.contains(code) { added.append(code) }
        Task { await queue.redeem([code], with: station) }
    }

    private func checked(_ date: Date, now: Date, format: EventsFormat) -> String {
        format.startOfDay(date) == format.startOfDay(now) ? format.time(date) : format.day(date)
    }

    private func prefetchAfterglowSticker() async {
        guard inputs.remoteArt, let url = inputs.companion.stickerURL(for: .codesAfterglow) else {
            afterglowSticker = nil
            return
        }
        if afterglowSticker?.url == url { return }
        let pixels = PublicImageCache.bucketedPixelSize(CGSize(width: 88, height: 88), scale: displayScale)
        if let cgImage = await PublicImageCache.shared.image(for: url, maxPixelSize: pixels), !Task.isCancelled {
            afterglowSticker = (url, cgImage)
        }
    }

    private func shareItem(_ afterglow: EventsCeremony.AfterglowState, stampDate: String) -> RenderedSharePNG {
        let scale = max(displayScale, 1)
        let remoteArt = inputs.remoteArt
        let stickerURL = remoteArt ? inputs.companion.stickerURL(for: .codesAfterglow) : nil
        let cached = afterglowSticker.flatMap { $0.url == stickerURL ? $0.image : nil }
        let pixels = PublicImageCache.bucketedPixelSize(CGSize(width: 88, height: 88), scale: scale)
        return RenderedSharePNG {
            let stickerCGImage: CGImage?
            if let cached {
                stickerCGImage = cached
            } else if let stickerURL {
                stickerCGImage = await PublicImageCache.shared.image(for: stickerURL, maxPixelSize: pixels)
            } else {
                stickerCGImage = nil
            }
            return await MainActor.run {
                let image = stickerCGImage.map { Image(decorative: $0, scale: scale) }
                let card = EventsKeepsakeShareCard(afterglow: afterglow, stampDate: stampDate, stickerImage: image)
                return RenderedSharePNG.renderCard(card, padding: 16, scale: scale)
            }
        }
    }

    #if DEBUG
    private func applyDebugCeremonyIfNeeded(board: EventsBoard, now: Date) {
        guard replay == nil else { return }
        let raw = navigation.extras(of: .events)["ceremony"] ?? navigation.extras(of: .today)["ceremony"]
        guard let raw, let debugStage = EventsCeremonyDebugStage(rawValue: raw) else { return }
        let source = board.codes.waiting.isEmpty ? board.codes.new : board.codes.waiting
        queue.setDebugCeremony(debugStage.ceremony(codes: source, version: board.version?.number, now: now))
    }
    #endif
}
