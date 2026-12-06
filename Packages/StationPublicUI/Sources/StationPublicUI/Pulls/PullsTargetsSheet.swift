import StationCore
import StationDesignKit
import SwiftUI

struct PullsEditTargetsSheet: View {
    let targets: [PullsBoard.Target]
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        StationDrawer(.workspace, layout: .plain) {
            VStack(alignment: .leading, spacing: 0) {
                StationDrawerHeader("Targets")
                    .padding(EdgeInsets(top: 22, leading: PublicMetric.gutter, bottom: 8, trailing: PublicMetric.gutter))
                List {
                    ForEach(targets) { target in
                        HStack(spacing: 12) {
                            AgentsPortrait(name: target.name, art: target.art, attribute: target.attribute, radius: 10,
                                           monogram: 13)
                                .frame(width: 40, height: 40)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(target.name).publicText(PullsStyle.cardTitle)
                                Text("\(target.percent)% by the horizon").publicText(PullsStyle.muted)
                            }
                        }
                        .listRowBackground(PublicColor.white.opacity(0.04))
                    }
                    .onMove { source, destination in
                        Task { await station.moveTargets(fromOffsets: source, toOffset: destination) }
                    }
                    .onDelete { offsets in
                        let removed = offsets.map { targets[$0].target }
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
}
