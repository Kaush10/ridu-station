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
    @State private var showsAccount = false
    @State private var copied = false
    @State private var saveFailed = false
    @State private var reviewingRemainder = false
    @State private var closingRun: UUID?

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

    private var codes: EventsBoard.Codes {
        #if DEBUG || TESTFLIGHT
        if let replay { return replay.codes }
        #endif
        return board.codes.includingManualRetries(in: inputs)
    }

    private var destination: String? {
        if isReplaying { return "Preview only" }
        guard codes.canRedeem else { return nil }
        let uid = EventsFormat.uidLine(codes.uid, region: codes.region)
        guard let name = inputs.account.role?.nickname, !name.isEmpty else { return uid }
        return "\(name) · \(uid)"
    }

    private var receipt: CodeReceipt? {
        guard let model = queue.ceremony else { return nil }
        if case .sealed = model.stage { return nil }
        return CodeReceipt(model)
    }

    var body: some View {
        let codes = codes
        let result = receipt
        StationDrawer(.fitted, spacing: 14, dismissDisabled: queue.isSavingReward, animatesFit: true) {
            StationDrawerHeader("Codes", subtitle: destination) {
                if !isReplaying {
                    if reviewingRemainder, result != nil {
                        Button("Results") { reviewingRemainder = false }
                            .buttonStyle(.plain).frame(minHeight: 44)
                    } else if let credit = result?.credit {
                        ShareLink(item: share(credit), preview: SharePreview("Redeemed rewards")) {
                            Image(systemName: "square.and.arrow.up")
                                .fixedPublicFont(.symbol(17, .semibold))
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Share rewards")
                    } else if result == nil && codes.canRedeem {
                        MetalKey("+ Code", compact: true) { adding = true }
                            .accessibilityLabel("Enter a code")
                    }
                }
            }
            if let result, !reviewingRemainder {
                CodeRewardDisplay(amount: result.countsCodes ? result.accepted : result.amount,
                                  caption: result.caption, countOnly: result.countsCodes,
                                  mail: result.finished ? .visible : .reserved)
                VStack(spacing: 0) {
                    ForEach(result.model.tickets) { ticket in
                        if ticket.id != result.model.tickets.first?.id { EventsHairline(color: EventsStyle.separator) }
                        CodeResultRow(ticket: ticket, receipt: result)
                    }
                }
                if saveFailed {
                    Text("Couldn’t update Plan. Try again.").publicText(PublicType.detail, color: PublicColor.amber)
                }
                completion(result)
            } else {
                let pending = result?.remaining(in: codes) ?? codes
                review(pending)
                actions(pending)
            }
        }
        .sheet(isPresented: $adding) {
            CodeEntrySheet(codes: codes, inputs: inputs, destination: destination) { code in
                adding = false
                start([code])
            }
        }
        .sheet(isPresented: $showsAccount) { AccountSignInSheet() }
        .onChange(of: station.accountRevision) { _, _ in
            adding = false
            reviewingRemainder = false
            saveFailed = false
        }
        .onDisappear {
            // Keep the receipt in place through dismissal. A swipe keeps it available on both tabs.
            if let closingRun, queue.ceremony?.runID == closingRun { queue.clearCeremony() }
        }
        .onChange(of: queue.plannerFailurePulse) { _, _ in saveFailed = true }
        .sensoryFeedback(PublicHaptics.success, trigger: queue.payoffSuccessPulse)
        .sensoryFeedback(PublicHaptics.warning, trigger: queue.payoffWarningPulse)
        #if DEBUG
        .onAppear { applyDebugCeremonyIfNeeded(board: board, now: inputs.now) }
        .onChange(of: inputs.catalog.generatedAt) { _, _ in
            applyDebugCeremonyIfNeeded(board: board, now: inputs.now)
        }
        #endif
        #if DEBUG || TESTFLIGHT
        .task(id: replayRequested) {
            if let replay, replayRequested {
                await replay.run(on: queue, reduceMotion: reduceMotion)
            }
        }
        #endif
    }

    @ViewBuilder private func review(_ codes: EventsBoard.Codes) -> some View {
        let list = codes.waiting
        let amount = list.flatMap(\.rewards).map(\.polychromes).reduce(0, +)
        let format = EventsFormat(region: inputs.region)
        if !list.isEmpty {
            CodeRewardDisplay(amount: amount > 0 ? amount : list.count,
                              caption: amount == 0 ? "Available" : (list.count == 1 ? "1 available code" : "\(list.count) available codes"),
                              countOnly: amount == 0, mail: .reserved)
            VStack(spacing: 0) {
                ForEach(list) { code in
                    if code.id != list.first?.id { EventsHairline(color: EventsStyle.separator) }
                    EventsCodeRow(code: code, line: EventsCodeLine(code, now: inputs.now, format: format),
                                  expiration: code.expires.map(format.day)) {
                        showsAccount = true
                    }
                }
            }
        } else {
            Text("No new codes").publicText(PublicType.rowTitle).frame(maxWidth: .infinity, minHeight: 64)
        }
        let history = CodeHistoryItem.history(codes, in: inputs)
        if !history.isEmpty {
            EventsHistoryFold(items: history)
        }
    }

    @ViewBuilder private func actions(_ codes: EventsBoard.Codes) -> some View {
        if !codes.canRedeem && !isReplaying {
            VStack(spacing: 8) {
                if let copy = EventsRedeemBay.guestCopy(for: codes) {
                    LitKey(copied ? "Copied" : copy.title, fillsWidth: true) {
                        EventsPasteboard.copy(copy.payload)
                        copied = true
                    }
                    .task(id: copied) {
                        guard copied else { return }
                        try? await Task.sleep(for: .seconds(1.5))
                        copied = false
                    }
                }
                Button("Sign in to redeem") { showsAccount = true }
                    .buttonStyle(.plain).frame(minHeight: 44)
            }
        } else if codes.waiting.isEmpty {
            LitKey("Done", fillsWidth: true) { dismiss() }
        } else if codes.waiting.contains(where: { EventsCodeLine.phase(of: $0) == .sessionExpired }) {
            LitKey("Sign in again", fillsWidth: true) { showsAccount = true }
        } else if let until = codes.waiting.compactMap({ code -> Date? in
            if case .rateLimited(let date) = EventsCodeLine.phase(of: code) { return date }
            return nil
        }).max() {
            VisibleClock(.periodic(from: .now, by: 1)) {
                Text("Try again in \(EventsFormat.seconds(until.timeIntervalSince(station.now())))")
                    .publicKeyReadout(.working)
            }
        } else {
            let sendable = codes.sendableEntries
            let label = sendable.count == 1 ? "Redeem code" : "Redeem \(sendable.count) codes"
            Button(isReplaying ? "Replay" : label) { start(sendable) }
                .buttonStyle(PublicKeyStyle(height: 52, label: EventsStyle.bigKey))
                .disabled(sendable.isEmpty || queue.isRunning)
                .accessibilityIdentifier("events.codes.redeem")
        }
    }

    @ViewBuilder private func completion(_ result: CodeReceipt) -> some View {
        VStack(spacing: 14) {
            if result.finished {
                if let credit = result.credit, !isReplaying, credit.totalPolychromes > 0 {
                    if credit.addedToPlanner {
                        Text("Added to Plan").publicKeyReadout(.confirmed, height: 48)
                    } else {
                        Button(queue.isSavingReward ? "Updating Plan…" : "Add \(EventsFormat.number(credit.totalPolychromes)) to Plan") {
                            saveFailed = false
                            Task { await queue.addAfterglowToPlanner(with: station) }
                        }
                        .buttonStyle(PublicKeyStyle(kind: .metal, height: 48, label: PublicType.keyLabel,
                                                    phase: queue.isSavingReward ? .working : .ready))
                        .disabled(queue.isSavingReward)
                    }
                }
                let canResume = result.interrupted && !isReplaying && !result.remaining(in: codes).new.isEmpty
                if canResume {
                    Button("Review remaining codes") {
                        guard !queue.isSavingReward else { return }
                        saveFailed = false
                        reviewingRemainder = true
                    }
                    .buttonStyle(PublicKeyStyle(height: 52, label: EventsStyle.bigKey))
                    .allowsHitTesting(!queue.isSavingReward)
                    Button("Done") { finish(result) }
                        .buttonStyle(.plain).frame(minHeight: 44)
                        .disabled(queue.isSavingReward)
                } else {
                    Button("Done") { finish(result) }
                        .buttonStyle(PublicKeyStyle(height: 52, label: EventsStyle.bigKey))
                        .allowsHitTesting(!queue.isSavingReward)
                }
            } else {
                Text(result.progressLabel).publicKeyReadout(.working, height: 48)
                Button("Close and keep redeeming") { dismiss() }.buttonStyle(.plain).frame(minHeight: 52)
            }
        }
    }

    private func finish(_ result: CodeReceipt) {
        guard !queue.isSavingReward else { return }
        closingRun = result.model.runID
        dismiss()
    }

    private func start(_ list: [EventsBoard.Code]) {
        #if DEBUG || TESTFLIGHT
        if isReplaying {
            replayRequested = true
            return
        }
        #endif
        let revision = station.accountRevision
        let version = board.version?.number
        Task {
            guard station.accountRevision == revision else { return }
            reviewingRemainder = false
            await queue.runCeremony(codes: list, version: version, with: station, reduceMotion: reduceMotion)
        }
    }

    private func share(_ credit: EventsCeremony.AfterglowState) -> RenderedSharePNG {
        let scale = displayScale
        return RenderedSharePNG {
            await MainActor.run {
                let amount = credit.totalPolychromes
                let card = VStack(alignment: .leading, spacing: 12) {
                    CodeRewardDisplay(amount: amount > 0 ? amount : credit.tickets.count,
                                      caption: "Ridu Station · Redeemed", countOnly: amount == 0)
                    ForEach(credit.bonusItems) { item in
                        HStack {
                            Text(item.name)
                            Spacer()
                            if let count = item.count { Text(EventsFormat.number(count)) }
                        }.publicText(PublicType.rowTitle)
                    }
                }.frame(width: 360)
                return RenderedSharePNG.renderCard(card, scale: scale)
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
