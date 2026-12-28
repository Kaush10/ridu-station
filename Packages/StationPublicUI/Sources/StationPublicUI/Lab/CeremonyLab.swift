#if DEBUG || TESTFLIGHT
import Foundation
import StationCore
import StationDesignKit
import SwiftUI

struct CeremonyLab: View {
    @State private var replay: Replay?
    @State private var alreadyUsed = false
    @State private var showsVisorHatch = false
    #if DEBUG && os(iOS)
    @State private var showsArtworkLab = false
    #endif
    @State private var showsOfficialArt = false
    @State private var showsOverhangLab = false
    @AppStorage(TodayClaimStage.replayKey) private var replaysPassClaim = false
    @AppStorage(TodayClaimStage.onceKey) private var passClaimOnce = false
    @AppStorage(TodayEngagementRow.replayKey) private var engagementOnce = false
    @AppStorage(TodayPass.showcaseKey) private var showcasePolychromes = 0
    @AppStorage(VisorColdLaunch.glareKey) private var visorGlare = VisorFinish.defaultGlare
    @AppStorage(VisorColdLaunch.hardwareKey) private var visorHardware = VisorHardware.standard
    @AppStorage(VisorColdLaunch.waitKey) private var visorWait = VisorWaitStyle.standard
    @AppStorage(VisorColdLaunch.readoutKey) private var visorReadout = VisorReadoutStyle.standard
    @FocusState private var editsPolychromes: Bool

    private enum Replay: String, Identifiable {
        case redeem, endgame, checkIn
        var id: String { rawValue }
    }

    var body: some View {
        StationDrawer(.fitted) {
            StationDrawerHeader("Ceremony Lab")
            Text("Replay ceremonies with sample data. Your account stays untouched.")
                .publicText(PublicType.detail)
            #if DEBUG && os(iOS)
            Button("Art Framing") { showsArtworkLab = true }
                .buttonStyle(.publicKey(.metal, fillsWidth: true))
            #endif
            CeremonyLabPreviews()
            VStack(spacing: 10) {
                Toggle("Already used (−2017)", isOn: $alreadyUsed)
                    .publicText(PublicType.rowTitle)
                    .tint(PublicColor.actionGreen)
                Toggle(isOn: $replaysPassClaim) {
                    Text("Daily pass claim every time")
                        .publicText(PublicType.rowTitle)
                    Text("Plays on each open of pass mode on Today")
                        .publicText(PublicType.detail)
                }
                .tint(PublicColor.actionGreen)
                Button(passClaimOnce && engagementOnce ? "Today Replay Armed" : "Replay Pass Claim and Engagement Once") {
                    passClaimOnce = true
                    engagementOnce = true
                }
                    .buttonStyle(.publicKey(.metal, fillsWidth: true))
                    .disabled(passClaimOnce && engagementOnce)
                LabeledContent {
                    // Writes on every keystroke: a number pad has no return key to commit with.
                    TextField("0", text: Binding(
                        get: { showcasePolychromes == 0 ? "" : String(showcasePolychromes) },
                        set: { showcasePolychromes = Int($0.filter(\.isNumber).prefix(9)) ?? 0 }
                    ))
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                    .focused($editsPolychromes)
                    .multilineTextAlignment(.trailing)
                    .publicText(PublicType.rowTitle)
                } label: {
                    Text("Extra Polychromes")
                        .publicText(PublicType.rowTitle)
                    Text("Added to TOTAL COLLECTED on screen only")
                        .publicText(PublicType.detail)
                }
                CeremonyLabTicketPicker()
                Button("Redeem Claim") { replay = .redeem }
                    .buttonStyle(.publicKey(.lit, fillsWidth: true))
                Button("Endgame Afterglow") { replay = .endgame }
                    .buttonStyle(.publicKey(.metal, fillsWidth: true))
                Button("HoYoLAB check-in") { replay = .checkIn }
                    .buttonStyle(.publicKey(.metal, fillsWidth: true))
                VisorGlareSlider(glare: $visorGlare)
                VisorHardwarePicker(hardware: $visorHardware)
                VisorWaitPicker(wait: $visorWait)
                VisorReadoutPicker(readout: $visorReadout)
                Button("Visor Hatch 3D Prototype") { showsVisorHatch = true }
                    .buttonStyle(.publicKey(.metal, fillsWidth: true))
                #if DEBUG
                Button("Official Icons and A7 Framing") { showsOfficialArt = true }
                    .buttonStyle(.publicKey(.metal, fillsWidth: true))
                Button("Overhang + PERF Lab") { showsOverhangLab = true }
                    .buttonStyle(.publicKey(.metal, fillsWidth: true))
                #endif
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { editsPolychromes = false }
            }
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $showsVisorHatch) {
            VisorHatchLab { showsVisorHatch = false }
        }
        #if DEBUG
        .fullScreenCover(isPresented: $showsArtworkLab) { ArtworkLab() }
        .fullScreenCover(isPresented: $showsOfficialArt) {
            OfficialArtLab { showsOfficialArt = false }
        }
        .fullScreenCover(isPresented: $showsOverhangLab) {
            OverhangAndPerfLab { showsOverhangLab = false }
        }
        #endif
        #endif
        .sheet(item: $replay) { replay in
            let now = Date()
            switch replay {
            case .redeem:
                CeremonyLabRedemption(replay: CeremonyLabRedeemReplay(now: now, alreadyUsed: alreadyUsed))
            case .endgame:
                EndgameAfterglowSheet(plan: CeremonyLabSamples.endgame(now: now),
                                      format: EndgameFormat(region: .america), mode: .ceremonyLabReplay)
            case .checkIn:
                CeremonyLabCheckIn(inputs: CeremonyLabSamples.inputs(now: now))
            }
        }
    }
}

private struct CeremonyLabRedemption: View {
    let replay: CeremonyLabRedeemReplay
    @State private var queue = EventsRedeemQueue()

    var body: some View {
        EventsCodesSheet(replay: replay)
            .environment(queue)
    }
}

private struct CeremonyLabCheckIn: View {
    let inputs: PublicInputs
    @State private var signed = false

    var body: some View {
        StationDrawer(.fitted) {
            StationDrawerHeader("HoYoLAB check-in")
            TodayCheckInRitual(window: CeremonyLabSamples.checkIn(in: inputs, signed: signed)) {
                signed = true
            }
        }
    }
}

struct CeremonyLabRedeemReplay {
    let inputs: PublicInputs
    let codes: EventsBoard.Codes
    private let usedCode: String?

    init(now: Date, alreadyUsed: Bool) {
        inputs = CeremonyLabSamples.inputs(now: now)
        let first = EventsBoard.Code(code: "LABFIRST", rewards: [PublicReward("Polychrome ×100")],
                                     expires: nil, status: .new(CodeRedemption(accountLinked: true)))
        let second = EventsBoard.Code(code: "LABSECOND", rewards: [PublicReward("Polychrome ×100"), PublicReward("Dennies ×30,000")],
                                      expires: nil, status: .new(CodeRedemption(accountLinked: true)))
        codes = EventsBoard.Codes(new: [first, second], redeemed: [], expired: [], newPolychromes: 200,
                                  uid: nil, region: inputs.region, canRedeem: true)
        usedCode = alreadyUsed ? first.code : nil
    }

    func run(on queue: EventsRedeemQueue, reduceMotion: Bool) async {
        await queue.runCeremony(codes: codes.waiting, version: nil, reduceMotion: reduceMotion, now: { inputs.now }) { code in
            try? await Task.sleep(for: .milliseconds(350))
            return code.rawValue == usedCode ? .alreadyRedeemed : .redeemed
        }
    }
}

enum CeremonyLabSamples {
    static func inputs(now: Date) -> PublicInputs {
        var inputs = PublicInputs(now: now)
        inputs.remoteArt = false
        return inputs
    }

    static func checkIn(in inputs: PublicInputs, signed: Bool) -> TodayCheckInWindow {
        let rewards = [
            CheckIn.Reward(name: "Dennies", count: 1_000),
            CheckIn.Reward(name: "Official Investigator Log", count: 2),
            CheckIn.Reward(name: "W-Engine Power Supply", count: 2),
            CheckIn.Reward(name: "Polychrome", count: 20),
        ]
        return TodayCheckInWindow(CheckIn(signedToday: signed, totalDays: signed ? 4 : 3, rewards: rewards), in: inputs)
    }

    static func endgame(now: Date) -> EndgameAfterglowPlan {
        let runs = [
            AssaultCycle.Run(boss: "Marionette", stars: 3, score: 38_640),
            AssaultCycle.Run(boss: "Pompey", stars: 3, score: 30_220),
            AssaultCycle.Run(boss: "Dullahan", stars: 3, score: 28_140),
        ]
        let bosses = runs.map { run in
            EndgameBossCard(name: run.boss, shortName: run.boss, weaknesses: [], resistances: [], buffs: [],
                            art: nil, run: EndgameRun(stars: run.stars, score: run.score, lineup: nil, delta: nil),
                            fits: nil, isAdversity: false, stunDuration: nil, stunMultiplier: nil,
                            suggestedSpecialty: nil, hasCompanionIntel: false)
        }
        let cycle = AssaultCycle(id: 0, opens: now, closes: now.addingTimeInterval(14 * 86_400),
                                 stars: runs.map(\.stars).reduce(0, +), score: runs.map(\.score).reduce(0, +), runs: runs)
        let record = EndgameAfterglowRecord(cycleID: cycle.id, baselineRuns: [
            "marionette": .init(stars: 2, score: 17_400),
            "pompey": .init(stars: 3, score: 30_220),
            "dullahan": .init(stars: 3, score: 28_140),
        ])
        return EndgameAfterglowPlan.detect(cycle: cycle, bosses: bosses, last: nil, archivedAssault: [], record: record)
    }
}

/// The dark glass's studio reflection, 0 to 1, saved for the cold launch. In the Ceremony Lab and the hatch's HUD.
struct VisorGlareSlider: View {
    @Binding var glare: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Glare \(Int((glare * 100).rounded()))%").publicText(PublicType.detail)
            Slider(value: $glare, in: 0...1)
                .tint(PublicColor.liveGreen)
        }
    }
}

/// The faceplate's hardware, saved for the cold launch. In the Ceremony Lab and the hatch's HUD.
struct VisorHardwarePicker: View {
    @Binding var hardware: VisorHardware

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Hardware").publicText(PublicType.detail)
            Picker("Hardware", selection: $hardware) {
                ForEach(VisorHardware.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }
}

/// How the eyes spend the wait, saved for the cold launch.
struct VisorWaitPicker: View {
    @Binding var wait: VisorWaitStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Wait").publicText(PublicType.detail)
            Picker("Wait", selection: $wait) {
                ForEach(VisorWaitStyle.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }
}

/// The progress readout under the eyes, saved for the cold launch.
struct VisorReadoutPicker: View {
    @Binding var readout: VisorReadoutStyle

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Readout").publicText(PublicType.detail)
            Picker("Readout", selection: $readout) {
                ForEach(VisorReadoutStyle.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }
}
#endif
