import StationCore
import StationDesignKit
import SwiftUI

/// Paper `1BVU-1`.
struct PullsBody: View {
    let board: PullsBoard
    @Binding var horizon: GameDay?
    let present: (PullsSheet) -> Void
    @Environment(PublicStation.self) private var station

    var body: some View {
        VStack(alignment: .leading, spacing: PublicMetric.sectionGap) {
            if let alert = board.alert {
                PullsCallout(target: alert.target, title: alert.title, detail: alert.detail)
            }
            PullsSectionHeader("Pity", meta: board.pitySource).publicText(PullsStyle.sectionMeta)
                .padding(.top, board.alert == nil ? 0 : 10)
            PullsDials(dials: board.dials,
                       step: { channel, step in Task { await station.stepPity(on: channel, by: step) } },
                       toggle: { channel in Task { await station.toggleGuarantee(on: channel) } })
            if let note = board.pityNote {
                PullsPityNoteCard(note: note, importHistory: { present(.importHistory) }, markPulled: { present(.markPulled($0)) })
            }
            PullsBangbooBay(bangboo: board.bangboo)

            PullsSectionHeader("Wallet", meta: board.wallet.setLabel).publicText(PullsStyle.sectionMeta)
                .padding(.top, 10)
            PullsWalletCard(wallet: board.wallet, editWallet: { present(.wallet) },
                            setPlan: { plan in Task { await station.setIncome(plan) } },
                            horizon: $horizon,
                            commitHorizon: { day in
                                Task {
                                    await station.setHorizon(day)
                                    horizon = nil
                                }
                            })
            if let shortfall = board.shortfall { PullsShortfallCard(shortfall: shortfall) }

            PullsSectionHeader("Targets") {
                if !board.targets.isEmpty {
                    Button("Edit") { present(.editTargets) }
                        .publicText(PullsStyle.sectionMeta)
                        .frame(minHeight: 44)
                }
            }
            .padding(.top, 10)
            PullsTargetsCard(targets: board.targets, hint: board.targetHint,
                             markPulled: { present(.markPulled($0)) }, add: { present(.addTarget) })

            if let onNow = board.onNow {
                PullsSectionHeader("On now", meta: onNow.detail).publicText(PullsStyle.sectionMeta)
                    .padding(.top, 10)
                PullsOnNow(onNow: onNow)
            }
            if let next = board.next {
                PullsSectionHeader(next.title, meta: next.detail).publicText(PullsStyle.sectionMeta)
                    .padding(.top, 10)
                PullsNextPhase(next: next) { target in Task { await station.addTarget(target) } }
            }
            if let history = board.history {
                PullsSectionHeader("History", meta: history.keptLabel).publicText(PullsStyle.sectionMeta)
                    .padding(.top, 10)
                PullsHistoryRow(history: history) { present(.history(nil)) }
            }
        }
        .padding(EdgeInsets(top: 20, leading: PublicMetric.gutter, bottom: 32, trailing: PublicMetric.gutter))
    }
}
