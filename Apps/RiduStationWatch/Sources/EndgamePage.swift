import StationCore
import SwiftUI

struct EndgamePage: View {
    let snapshot: WatchStationSnapshot

    var body: some View {
        TimelineView(.everyMinute) { context in
            WatchEndgameFace(snapshot: snapshot, date: context.date)
        }
        .navigationTitle("Endgame")
    }
}
