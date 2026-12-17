import StationCore
import SwiftUI

/// Read-only weekly checklist and the Monday reset.
struct WeekliesPage: View {
    let snapshot: WatchStationSnapshot

    var body: some View {
        TimelineView(.everyMinute) { context in
            ScrollView {
                WeekliesContent(weeklies: snapshot.weeklies(at: context.date))
            }
            .scrollIndicators(.hidden)
        }
        .containerBackground(WatchColor.ground, for: .tabView)
        .navigationTitle("Weeklies")
    }
}

struct WeekliesContent: View {
    let weeklies: WatchStationSnapshot.Weeklies

    var body: some View {
        VStack(spacing: 6) {
            Well(padding: 8) { WeeklyRow(title: "Ridu Weekly", meter: weeklies.riduWeekly?.meter) }
            Well(padding: 8) { WeeklyRow(title: "Lost Void", meter: weeklies.lostVoidBounty?.meter) }
            Well(padding: 8) {
                WeeklyRow(title: "Notorious Hunt", meter: weeklies.notoriousHuntClears.map {
                    TodaySnapshot.Meter(current: $0, max: weeklies.notoriousHuntMax)
                })
            }
            if let resetsAt = weeklies.weeklyResetsAt {
                Text("Resets \(resetsAt.formatted(.dateTime.weekday().hour().minute()))")
                    .font(WatchType.caption).foregroundStyle(WatchColor.detail)
            }
        }
    }
}

struct WeeklyRow: View {
    let title: String
    let meter: TodaySnapshot.Meter?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(WatchType.row).foregroundStyle(WatchColor.text).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                Text(verbatim: meter.map { "\($0.current)/\($0.max)" } ?? "—")
                    .font(WatchType.value)
                    .foregroundStyle(meter == nil ? WatchColor.detail : WatchColor.phosphor)
                    .lineLimit(1)
                    .layoutPriority(1)
            }
            MeterBar(fraction: meter.map { Double($0.current) / Double(max(1, $0.max)) }, tint: WatchColor.phosphor)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(meter.map { "\(title), \($0.current) of \($0.max)" } ?? "\(title), not read")
    }
}
