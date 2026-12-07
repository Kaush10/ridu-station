import StationCore
import SwiftUI

/// Everything closing soon, soonest first, with when the iPhone last synced.
struct TimersPage: View {
    let snapshot: WatchStationSnapshot

    var body: some View {
        TimelineView(.everyMinute) { context in
            ScrollView {
                TimersContent(snapshot: snapshot, date: context.date)
            }
            .scrollIndicators(.hidden)
            .containerBackground(glow(at: context.date), for: .tabView)
        }
        .navigationTitle("Timers")
    }

    private func glow(at date: Date) -> LinearGradient {
        let urgent = snapshot.openTimers(at: date).contains { $0.isUrgent(at: date) }
        return LinearGradient(colors: [urgent ? WatchColor.amber.opacity(0.2) : WatchColor.ground, WatchColor.ground],
                              startPoint: .top, endPoint: .center)
    }
}

struct TimersContent: View {
    let snapshot: WatchStationSnapshot
    let date: Date

    var body: some View {
        let open = snapshot.openTimers(at: date)
        VStack(spacing: 6) {
            if open.isEmpty {
                Well {
                    Text("Nothing closing soon").font(WatchType.row).foregroundStyle(WatchColor.detail)
                }
            } else {
                Well(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(open.enumerated()), id: \.offset) { index, timer in
                            if index > 0 { WatchColor.wellRim.frame(height: 0.5).padding(.leading, 36) }
                            TimerRow(timer: timer, date: date)
                        }
                    }
                }
            }
            Text(syncLine)
                .font(WatchType.caption)
                .foregroundStyle(WatchColor.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
        }
    }

    private var syncLine: String {
        let minutes = (date.timeIntervalSince(snapshot.syncedAt) / 60).rounded(.down)
        let age = minutes < 1 ? "just now" : "\(WatchCountdown.precise(minutes * 60)) ago"
        return ["Synced \(age)", snapshot.proxyName].compactMap { $0 }.joined(separator: " · ")
    }
}

struct TimerRow: View {
    let timer: WatchStationSnapshot.Deadline
    let date: Date

    private var left: TimeInterval { timer.closesAt.timeIntervalSince(date) }

    var body: some View {
        let urgency = timer.urgencyColor(at: date)
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol)
                .font(WatchType.row)
                .foregroundStyle(urgency ?? WatchColor.muted)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(timer.title)
                    .font(WatchType.row)
                    .foregroundStyle(WatchColor.text)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(detail).font(WatchType.caption).foregroundStyle(WatchColor.detail)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Spacer(minLength: 4)
                    Text(WatchCountdown.precise(left))
                        .font(WatchType.value)
                        .foregroundStyle(urgency ?? WatchColor.text)
                        .fixedSize()
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(timer.title), \(detail), closes in \(WatchCountdown.precise(left))")
    }

    private var symbol: String {
        switch timer.kind {
        case .shiyuDefense: "shield.lefthalf.filled"
        case .deadlyAssault: "flame.fill"
        case .doubleDrop: "2.circle.fill"
        case .event: "calendar"
        }
    }

    private var detail: String {
        switch timer.kind {
        case .shiyuDefense(nil): "Shiyu Defense"
        case .shiyuDefense(.notAttempted?): "Unplayed"
        case .shiyuDefense(.reached(let frontier)?): "Frontier \(frontier)"
        case .shiyuDefense(.cleared(let rating, _, _)?): "\(rating.rawValue) clear"
        case .deadlyAssault(let stars, let maxStars): stars.map { "\($0)/\(maxStars) ★" } ?? "Deadly Assault"
        case .doubleDrop: "2× Drop"
        case .event: "Event"
        }
    }
}
