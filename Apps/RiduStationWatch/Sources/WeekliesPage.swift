import StationCore
import SwiftUI

/// Read-only weekly checklist and the Monday reset.
struct WeekliesPage: View {
    let snapshot: WatchStationSnapshot

    var body: some View {
        TimelineView(.everyMinute) { context in
            ScrollView {
                WeekliesContent(weeklies: snapshot.weeklies(at: context.date), date: context.date)
            }
            .scrollIndicators(.hidden)
        }
        .containerBackground(WatchColor.ground, for: .tabView)
        .navigationTitle("Weeklies")
    }
}

struct WeekliesContent: View {
    let weeklies: WatchStationSnapshot.Weeklies
    let date: Date

    var body: some View {
        VStack(spacing: 6) {
            Well {
                VStack(alignment: .leading, spacing: 10) {
                    WeeklyRow(title: "Ridu Weekly", meter: weeklies.riduWeekly?.meter)
                    WeeklyRow(title: "Lost Void Bounty", meter: weeklies.lostVoidBounty?.meter)
                    HuntRow(clears: weeklies.notoriousHuntClears, max: weeklies.notoriousHuntMax)
                }
            }
            if let resetsAt = weeklies.weeklyResetsAt {
                let left = WatchCountdown.precise(resetsAt.timeIntervalSince(date))
                Label("Resets in \(left)", systemImage: "arrow.clockwise")
                    .font(WatchType.caption)
                    .foregroundStyle(WatchColor.detail)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Weeklies reset in \(left)")
            }
        }
    }
}

struct WeeklyRow: View {
    let title: String
    let meter: TodaySnapshot.Meter?

    private var done: Bool { meter.map { $0.current >= $0.max } ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(WatchType.row).foregroundStyle(WatchColor.text).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                Text(verbatim: meter.map { "\($0.current)/\($0.max)" } ?? "—")
                    .font(WatchType.value)
                    .foregroundStyle(done ? WatchColor.phosphor : WatchColor.detail)
                    .lineLimit(1)
                    .layoutPriority(1)
            }
            MeterBar(fraction: meter.map { Double($0.current) / Double(max(1, $0.max)) }, tint: WatchColor.phosphor)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(meter.map { "\(title), \($0.current) of \($0.max)" } ?? "\(title), not read")
    }
}

/// Notorious Hunt's rewarded clears as pips.
struct HuntRow: View {
    let clears: Int?
    let max: Int

    var body: some View {
        HStack(alignment: .center) {
            Text("Notorious Hunt").font(WatchType.row).foregroundStyle(WatchColor.text).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 4)
            HStack(spacing: 4) {
                ForEach(0..<max, id: \.self) { pip in
                    RoundedRectangle(cornerRadius: WatchRadius.bay)
                        .fill(pip < (clears ?? 0) ? WatchColor.phosphor : WatchColor.track)
                        .frame(width: 10, height: 10)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(clears.map { "Notorious Hunt, \($0) of \(max) rewarded clears" } ?? "Notorious Hunt, not read")
    }
}
