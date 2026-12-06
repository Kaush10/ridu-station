import StationCore
import StationDesignKit
import SwiftUI

struct StageBuffsSheet: View {
    let cycleId: String?
    @Environment(PublicStation.self) private var station

    var body: some View {
        let inputs = station.inputs
        let board = StageBuffsBoard(inputs, cycleId: cycleId)

        StationDrawer(.fitted) {
            if let savedAt = board.offlineSavedAt {
                StationOfflinePill(savedText: CodexFormat.savedTime(savedAt, timeZone: inputs.region.timeZone))
            }
            StationDrawerHeader("Stage Buffs")
            if board.buffs.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("NO BUFFS CACHED").publicText(CodexStyle.kicker)
                    Text("Selectable Deadly Assault buffs appear once a cycle brief is loaded.")
                        .publicText(CodexStyle.detail)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .publicSurface(.slab())
            } else {
                ForEach(board.buffs) { buff in
                    StructuredMechanicCard(
                        kicker: "Selectable Buff",
                        title: buff.name,
                        mechanic: buff.mechanic
                    )
                }
            }
        }
        .task {
            if station.inputs.companion.currentAssaultBrief == nil {
                await station.loadAssaultBriefs()
            }
        }
    }
}
