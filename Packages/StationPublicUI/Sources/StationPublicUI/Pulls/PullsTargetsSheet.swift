import StationCore
import StationDesignKit
import SwiftUI

struct PullsEditTargetsSheet: View {
    let board: PullsBoard
    let oddsUnavailable: Bool
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let queue = board.simulation.planner.queue
        let fallback = board.odds == nil ? PullsContext(station.inputs, engine: GachaProbabilityEngine()) : nil
        StationDrawer(.workspace, layout: .plain) {
            VStack(alignment: .leading, spacing: 0) {
                StationDrawerHeader("Targets")
                    .padding(EdgeInsets(top: 22, leading: PublicMetric.gutter, bottom: 8, trailing: PublicMetric.gutter))
                List {
                    // The queue is available before the simulation has produced percentages.
                    ForEach(queue, id: \.self) { target in
                        row(target, result: board.targets.first { $0.target == target }, fallback: fallback)
                            .listRowBackground(PublicColor.white.opacity(0.04))
                    }
                    .onMove { source, destination in
                        Task { await station.moveTargets(fromOffsets: source, toOffset: destination) }
                    }
                    .onDelete { offsets in
                        let removed = offsets.map { queue[$0] }
                        Task { await station.removeTargets(removed) }
                    }
                }
                #if os(iOS)
                .environment(\.editMode, .constant(.active))
                #endif
                .scrollContentBackground(.hidden)
            }
        } footer: {
            LitKey("Done", fillsWidth: true) { dismiss() }
                .padding(EdgeInsets(top: 10, leading: PublicMetric.gutter, bottom: 10, trailing: PublicMetric.gutter))
        }
    }

    private func row(_ target: PullTarget, result: PullsBoard.Target?, fallback: PullsContext?) -> some View {
        let name = result?.name ?? fallback?.name(of: target) ?? target.description
        let agent = fallback?.catalog.agent(target.agent)
        let art: URL? = switch target.copy {
        case .mindscape: agent?.portrait
        case .wEngine: fallback?.catalog.signatureWEngine(of: target.agent)?.icon
        }
        return HStack(spacing: 12) {
            AgentsPortrait(name: name, art: result?.art ?? fallback?.art(art),
                           attribute: result?.attribute ?? agent?.attribute, radius: 10, monogram: 13)
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).publicText(PullsStyle.cardTitle)
                if let result {
                    Text("\(result.percent)% by the horizon").publicText(PullsStyle.muted)
                } else if oddsUnavailable {
                    Text("Odds unavailable").publicText(PullsStyle.muted)
                } else {
                    PublicLoadingLine(width: 108)
                        .accessibilityLabel("Updating target odds")
                }
            }
        }
    }
}
