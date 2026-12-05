import StationCore
import StationDesignKit
import SwiftUI

struct TodayCheckInWindow {
    struct Day: Identifiable, Equatable {
        enum State: Equatable {
            case complete
            case today(signed: Bool)
            case upcoming
        }

        let id: Int
        let state: State
        let reward: CheckIn.Reward?

        var isSigned: Bool { state == .complete || state == .today(signed: true) }
    }

    let days: [Day]
    let summary: String
    let signedToday: Bool

    init(_ checkIn: CheckIn, in inputs: PublicInputs) {
        let date = inputs.clock.day(containing: inputs.now)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = inputs.region.timeZone
        calendar.locale = Locale(identifier: "en_US")
        let month = calendar.monthSymbols[date.month - 1]
        let total = max(0, checkIn.totalDays)
        let index = total - (checkIn.signedToday ? 1 : 0)
        let last = calendar.range(of: .day, in: .month, for: inputs.clock.start(of: date))?.count ?? 31
        let block = min(max(0, index), last - 1) / 7
        let first = block * 7
        days = (first..<min(first + 7, last)).map { slot in
            let state: Day.State
            if slot == index {
                state = .today(signed: checkIn.signedToday)
            } else {
                state = slot < total ? .complete : .upcoming
            }
            let reward = checkIn.rewards.indices.contains(slot) ? checkIn.rewards[slot] : nil
            return Day(id: slot + 1, state: state, reward: reward)
        }
        signedToday = checkIn.signedToday
        let possibleDays = date.day - (signedToday ? 0 : 1)
        summary = total <= possibleDays
            ? "\(total) of \(date.day) signed in \(month)" : "\(total) signed in \(month)"
    }
}

struct TodayCheckInRitual: View {
    let window: TodayCheckInWindow
    @Environment(PublicStation.self) private var station

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                tiles
                ScrollView(.horizontal) { tiles }
                    .scrollIndicators(.hidden)
            }
            .publicSurface(.well(radius: 16))
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("HoYoLAB check-in").publicText(PublicType.rowTitle)
                    Text(window.summary).publicText(PublicType.detail)
                    if case .failed = station.checkInAction, !window.signedToday {
                        Text("Check-in failed. Try again.").publicText(PublicType.detail, color: PublicColor.down)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                signControl
            }
            .padding(.leading, 4)
        }
        .padding(12)
        .publicSurface(.slab(shape: .continuous(28)))
    }

    private var tiles: some View {
        HStack(spacing: 4) {
            ForEach(window.days) { day in
                TodayCheckInTile(day: day)
            }
        }
        .padding(6)
    }

    @ViewBuilder private var signControl: some View {
        if window.signedToday {
            HStack(spacing: 5) {
                Image(systemName: "checkmark").foregroundStyle(PublicColor.up)
                Text("Signed").publicText(PublicType.keyLabel)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Signed in today")
        } else {
            LitKey("Sign") { Task { await station.signCheckIn() } }
                .disabled(station.checkInAction == .signing)
                .accessibilityHint("Checks in on HoYoLAB")
        }
    }
}

private struct TodayCheckInTile: View {
    let day: TodayCheckInWindow.Day

    var body: some View {
        VStack(spacing: 2) {
            Text("\(day.id)")
                .publicText(PublicTextStyle(12, .bold, tabular: true, color: isToday ? PublicColor.text : PublicColor.detail))
            badge.frame(height: 46)
        }
        .frame(minWidth: isToday && isPolychrome ? 48 : 32, maxWidth: .infinity)
        .frame(height: 84)
        .publicSurface(isToday ? .metalKey(shape: .rounded(10)) : .well(radius: 10))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isToday ? "Day \(day.id), today" : "Day \(day.id)")
        .accessibilityValue(accessibilityValue)
    }

    @ViewBuilder private var badge: some View {
        if day.isSigned {
            OLEDChromaSeal(.claimedCheck)
                .padding(3)
                .background(PublicColor.up.opacity(0.24), in: Capsule())
        } else if let reward = day.reward {
            if isToday && isPolychrome {
                OLEDChromaSeal(.checkInReward(amount: reward.count))
            } else {
                VStack(spacing: 4) {
                    Image(systemName: symbol(for: reward))
                        .fixedPublicFont(.symbol(16, .semibold))
                        .foregroundStyle(PublicColor.figureDim)
                    Text(reward.count >= 1_000 ? TodayFormat.number(reward.count) : "×\(reward.count)")
                        .publicText(PublicTextStyle(10, .semibold, tabular: true, color: PublicColor.figureDim, maxScale: 1.2))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
                .padding(.horizontal, 3)
            }
        } else {
            Image(systemName: "minus").fixedPublicFont(.symbol(12)).foregroundStyle(PublicColor.muted)
        }
    }

    private var isToday: Bool {
        if case .today = day.state { true } else { false }
    }

    private var isPolychrome: Bool { day.reward?.name.caseInsensitiveCompare("Polychrome") == .orderedSame }

    private var accessibilityValue: String {
        if day.isSigned { return "Signed" }
        if let reward = day.reward { return "\(reward.count) \(reward.name)" }
        return "Reward unavailable"
    }

    private func symbol(for reward: CheckIn.Reward) -> String {
        if isPolychrome { return "diamond.fill" }
        switch reward.name {
        case "Dennies": return "centsign.circle"
        case "Official Investigator Log": return "book.closed.fill"
        case "W-Engine Power Supply": return "bolt.batteryblock.fill"
        default: return "gift.fill"
        }
    }
}
