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
    let summaryLead: String
    let summaryTail: String
    let signedToday: Bool

    var summary: String { summaryLead + summaryTail }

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
        summaryLead = total <= possibleDays ? "\(total) of \(date.day)" : "\(total)"
        summaryTail = " signed in \(month)"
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
                    Text("HoYoLAB check-in").publicText(PublicType.rowTitleLarge)
                    summaryText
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

    private var summaryText: some View {
        let lead = Text(window.summaryLead)
            .foregroundStyle(PublicColor.text)
            .fontWeight(.semibold)
        let tail = Text(window.summaryTail)
            .foregroundStyle(PublicColor.muted)
        return Text("\(lead)\(tail)")
            .publicText(PublicTextStyle(13, tabular: true, color: PublicColor.muted, maxScale: 1.3))
    }

    private var tiles: some View {
        HStack(spacing: 5) {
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
        VStack(spacing: 0) {
            Text("\(day.id)")
                .publicText(PublicTextStyle(11, isToday ? .bold : .semibold, tabular: true, color: dayNumberColor, maxScale: 1.2))
            Spacer(minLength: 2)
            badge
            Spacer(minLength: 0)
            footer
        }
        .padding(.top, 9)
        .padding(.bottom, isToday && !day.isSigned ? 9 : 12)
        .frame(width: isToday && !day.isSigned ? 60 : nil)
        .frame(minWidth: isToday && !day.isSigned ? 60 : 34, maxWidth: isToday && !day.isSigned ? 60 : .infinity)
        .frame(height: 84)
        .overlay(alignment: .bottom) {
            if showRankAccent {
                Rectangle()
                    .fill(PublicColor.checkInRankAccent)
                    .frame(height: 3)
                    .shadow(color: PublicColor.checkInRankAccent.opacity(0.5), radius: 4)
            }
        }
        .clipShape(.rect(cornerRadius: 10))
        .publicSurface(tileSurface)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isToday ? "Day \(day.id), today" : "Day \(day.id)")
        .accessibilityValue(accessibilityValue)
    }

    @ViewBuilder private var badge: some View {
        if day.isSigned {
            Circle()
                .fill(PublicColor.lampGreen)
                .frame(width: 22, height: 22)
                .overlay {
                    Image(systemName: "checkmark")
                        .fixedPublicFont(.symbol(10.5, .bold))
                        .foregroundStyle(PublicColor.checkInCheckInk)
                }
                .shadow(color: PublicColor.up.opacity(0.35), radius: 4)
        } else if let reward = day.reward {
            if isToday && isPolychrome {
                OLEDChromaSeal(.checkInReward(amount: reward.count))
            } else if isPolychrome {
                PolychromeGlyph().frame(width: 24, height: 24)
            } else {
                Image(systemName: symbol(for: reward))
                    .fixedPublicFont(.symbol(18, .semibold))
                    .foregroundStyle(PublicColor.figureDim)
                    .frame(height: 26)
            }
        } else {
            Image(systemName: "minus")
                .fixedPublicFont(.symbol(12))
                .foregroundStyle(PublicColor.muted)
        }
    }

    @ViewBuilder private var footer: some View {
        if day.isSigned {
            Color.clear.frame(height: 13)
        } else if isToday && isPolychrome {
            EmptyView()
        } else if let reward = day.reward {
            Text(reward.count >= 1_000 ? TodayFormat.number(reward.count) : "×\(reward.count)")
                .publicText(PublicTextStyle(11, .semibold, tabular: true, color: PublicColor.figureDim, maxScale: 1.15))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .padding(.horizontal, 2)
        } else {
            Color.clear.frame(height: 13)
        }
    }

    private var dayNumberColor: Color {
        if isToday && !day.isSigned { return PublicColor.text }
        if day.isSigned { return PublicColor.checkInDayMuted }
        return PublicColor.detail
    }

    private var tileSurface: PublicSurface {
        if isToday && !day.isSigned { return Self.todaySurface }
        if day.isSigned { return Self.completedSurface }
        return Self.upcomingSurface
    }

    private var showRankAccent: Bool {
        guard !day.isSigned, !isToday, let name = day.reward?.name else { return false }
        return name == "W-Engine Power Supply" || name == "Senior Investigator Log"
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
        case "Official Investigator Log", "Senior Investigator Log": return "book.closed.fill"
        case "W-Engine Power Supply": return "bolt.batteryblock.fill"
        default: return "gift.fill"
        }
    }

    private static let completedSurface = PublicSurface(
        shape: .rounded(10),
        paints: [.vertical([(0x23252AFF, 0), (0x1B1D20FF, 1)])],
        shadows: [.inset(0, 1, 0, 0, 0xFFFFFF14), .outer(0, 0, 0, 1, 0x000000FF)]
    )

    private static let todaySurface = PublicSurface(
        shape: .rounded(10),
        paints: [.vertical([(0x3E4147FF, 0), (0x2C2E33FF, 0.55), (0x24262AFF, 1)])],
        shadows: [.inset(0, 1, 0, 0, 0xFFFFFF47), .inset(0, 0, 0, 1, 0xFFFFFF14), .outer(0, 0, 0, 1, 0x000000FF),
                  .outer(0, 0, 16, 0, 0xFFFFFF14), .outer(0, 8, 14, -6, 0x000000E6)]
    )

    private static let upcomingSurface = PublicSurface(
        shape: .rounded(10),
        paints: [.vertical([(0x2E3035FF, 0), (0x23252AFF, 1)])],
        shadows: [.inset(0, 1, 0, 0, 0xFFFFFF24), .inset(0, 0, 0, 1, 0xFFFFFF0F), .outer(0, 0, 0, 1, 0x000000FF)]
    )
}
