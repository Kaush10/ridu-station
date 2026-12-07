import Foundation
import StationCore
import StationDesignKit
import SwiftUI

enum CeremonyLabAccess {
    static var isAvailable: Bool {
        #if DEBUG
        let isDebug = true
        #else
        let isDebug = false
        #endif
        return isAvailable(isDebug: isDebug, receiptLastPathComponent: Bundle.main.appStoreReceiptURL?.lastPathComponent)
    }

    static func isAvailable(isDebug: Bool, receiptLastPathComponent: String?) -> Bool {
        isDebug || receiptLastPathComponent == "sandboxReceipt"
    }
}

struct CeremonyLab: View {
    @State private var replay: Replay?
    @State private var alreadyUsed = false

    private enum Replay: String, Identifiable {
        case redeem, endgame, checkIn
        var id: String { rawValue }
    }

    var body: some View {
        StationDrawer(.fitted) {
            StationDrawerHeader("Ceremony Lab")
            Text("Replay ceremonies with sample data. Your account stays untouched.")
                .publicText(PublicType.detail)
            VStack(spacing: 10) {
                Toggle("Already used (−2017)", isOn: $alreadyUsed)
                    .publicText(PublicType.rowTitle)
                    .tint(PublicColor.actionGreen)
                Button("Redeem Claim") { replay = .redeem }
                    .buttonStyle(.publicKey(.lit, fillsWidth: true))
                Button("Endgame Afterglow") { replay = .endgame }
                    .buttonStyle(.publicKey(.metal, fillsWidth: true))
                Button("Check-In Stamp Ritual") { replay = .checkIn }
                    .buttonStyle(.publicKey(.metal, fillsWidth: true))
            }
        }
        .sheet(item: $replay) { replay in
            let now = Date()
            switch replay {
            case .redeem:
                CeremonyLabRedemption(replay: CeremonyLabRedeemReplay(now: now, alreadyUsed: alreadyUsed))
            case .endgame:
                EndgameAfterglowSheet(plan: CeremonyLabSamples.endgame(now: now), initialBossName: nil,
                                      format: EndgameFormat(region: .america), mode: .replay)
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
            StationDrawerHeader("Check-In Stamp Ritual")
            TodayCheckInRitual(window: CeremonyLabSamples.checkIn(in: inputs, signed: signed), inputs: inputs) {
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
                                  checkedAt: now, uid: nil, region: inputs.region, canRedeem: true)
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
