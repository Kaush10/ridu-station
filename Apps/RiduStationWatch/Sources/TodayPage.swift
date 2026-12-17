import StationCore
import SwiftUI

struct TodayPage: View {
    let station: WatchStation
    let snapshot: WatchStationSnapshot
    @AppStorage("station.watch.finish") private var picked = WatchFinish.stock
    @State private var showingFinishes = false

    var body: some View {
        TimelineView(.everyMinute) { context in
            ScrollView {
                WatchToday(snapshot: snapshot, date: context.date, claim: station.state.claim,
                           finish: snapshot.finishesUnlocked == true ? picked : .stock,
                           choose: { showingFinishes = true }) {
                    guard let uid = snapshot.uid else { return }
                    Task { await station.claimDailyCheckIn(uid: uid) }
                }
            }.scrollIndicators(.hidden)
        }
        .navigationTitle("Today")
        .sheet(isPresented: $showingFinishes) {
            NavigationStack {
                ScrollView {
                    WatchFinishPicker(picked: $picked, unlocked: snapshot.finishesUnlocked == true)
                }
                .scrollIndicators(.hidden)
                .navigationTitle("Finishes")
            }
        }
    }
}
