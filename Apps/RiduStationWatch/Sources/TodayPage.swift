import StationCore
import SwiftUI

struct TodayPage: View {
    let station: WatchStation
    let snapshot: WatchStationSnapshot

    var body: some View {
        TimelineView(.everyMinute) { context in
            ScrollView {
                WatchToday(snapshot: snapshot, date: context.date, claim: station.state.claim) {
                    guard let uid = snapshot.uid else { return }
                    Task { await station.claimDailyCheckIn(uid: uid) }
                }
            }.scrollIndicators(.hidden)
        }
        .navigationTitle("Today")
    }
}
