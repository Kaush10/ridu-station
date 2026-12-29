import StationCore
import StationDesignKit
import SwiftUI

struct TodayCheckInWindow: Equatable {
    nonisolated struct Day: Identifiable, Equatable {
        enum State: Equatable {
            case complete
            case today(signed: Bool)
            case upcoming, missed
        }

        let id: Int
        let state: State
        let reward: CheckIn.Reward?

        var isToday: Bool {
            if case .today = state { true } else { false }
        }

        var isSigned: Bool { state == .complete || state == .today(signed: true) }
    }

    let days: [Day]
    let month: String
    let remoteArt: Bool
    let total: Int
    let blocked: HoYoLABError?
    let today: Day
    var signedToday: Bool { today.isSigned }

    var count: String { total == 1 ? "1 day" : "\(total) days" }

    func selected(_ id: Int?) -> Day {
        days.first { $0.id == id } ?? today
    }

    private static let englishMonths = [
        "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December",
    ]

    init(_ checkIn: CheckIn, in inputs: PublicInputs) {
        remoteArt = inputs.remoteArt
        let date = inputs.clock.day(containing: inputs.now)
        let calendar = EventsBoard.calendar(for: inputs.region)
        month = Self.englishMonths[date.month - 1]
        total = max(0, checkIn.totalDays)
        let current = total - (checkIn.signedToday ? 1 : 0)
        let last = calendar.range(of: .day, in: .month, for: inputs.clock.start(of: date))?.count ?? 31
        let index = min(max(0, current), last - 1)
        let first = min(index / 7 * 7, last - 7)
        let signed = checkIn.signedToday
        let todaySlot = Day(id: index + 1, state: .today(signed: signed), reward: checkIn.todaysReward)
        today = todaySlot
        days = (first..<(first + 7)).map { slot in
            if slot == index { return todaySlot }
            let reward = checkIn.rewards.indices.contains(slot) ? checkIn.rewards[slot] : nil
            let missed = checkIn.lastReachableDay.map { slot >= $0 } ?? false
            let state: Day.State = slot < index ? .complete : missed ? .missed : .upcoming
            return Day(id: slot + 1, state: state, reward: reward)
        }
        switch inputs.gate {
        case .paused(let error, _): blocked = error
        case .retryLater(let error, let date) where date > inputs.now: blocked = error
        default: blocked = nil
        }
    }
}

enum CheckInControl: Equatable {
    case ready, sending, received, retry, account(PublicAccountPage), paused(String), upcoming, missed

    init(window: TodayCheckInWindow, action: CheckInAction, selection: Int?) {
        let day = window.selected(selection)
        if day.isSigned { self = .received }
        else if day.state == .missed { self = .missed }
        else if !day.isToday { self = .upcoming }
        else if action == .signing { self = .sending }
        else if let reason = window.blocked {
            self = switch reason {
            case .captchaRequired, .chroniclePrivate: .account(.verify)
            case .sessionExpired: .account(.signIn)
            case .offline: .paused("Check connection")
            default: .paused("Try again later")
            }
        } else if case .failed = action { self = .retry }
        else { self = .ready }
    }
}

struct TodayCheckInRitual: View {
    let window: TodayCheckInWindow
    var action: CheckInAction = .idle
    var onAccount: ((PublicAccountPage) -> Void)?
    let onSign: () async -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.displayScale) private var displayScale
    @Environment(\.stationSheetSurface) private var sheetSurface
    @State private var selection: Int?

    var body: some View {
        VStack(spacing: 11) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    title.fixedSize()
                    Spacer(minLength: 0)
                    progress.fixedSize()
                }
                VStack(alignment: .leading, spacing: 3) {
                    title
                    progress
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 4)

            let selected = window.selected(selection)
            HStack(spacing: 0) {
                ForEach(window.days) { day in
                    Button {
                        selection = day.isToday ? nil : day.id
                    } label: {
                        CheckInSpine(day: day, selected: day.id == selected.id).equatable()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(day.isToday ? "Day \(day.id), today" : "Day \(day.id)")
                    .accessibilityValue(day.accessibilityValue)
                    .accessibilityAddTraits(day.id == selected.id ? .isSelected : [])
                    .accessibilityHint("Shows reward details")
                }
            }
            .disabled(action == .signing)
            .padding(.horizontal, 4)
            .padding(.vertical, 7)
            .background { PublicMorphSurface(TodaySurfaces.well16.resolved(for: sheetSurface)) }
            .sensoryFeedback(PublicHaptics.selection, trigger: selection)

            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                CheckInReward(reward: selected.reward, remoteArt: window.remoteArt)
                key(CheckInControl(window: window, action: action, selection: selection))
            }
            .padding(.horizontal, 4)
        }
        .padding(.horizontal, 12)
        .padding(.top, 15)
        .padding(.bottom, 12)
        .background {
            if sheetSurface == .glass {
                PublicSurface.slab(shape: .continuous(28)).resolved(for: sheetSurface).equatable()
            } else {
                PublicSlabBacking(cornerRadius: 28).equatable()
            }
        }
        .task(id: window.days.map { $0.reward?.icon }, priority: .utility) {
            guard window.remoteArt else { return }
            let size = CGSize(width: CheckInReward.edge, height: CheckInReward.edge)
            let pixels = PublicImageCache.bucketedPixelSize(size, scale: displayScale)
            var seen = Set<URL>()
            for day in [window.today] + window.days {
                guard !Task.isCancelled else { return }
                guard let url = day.reward?.icon, seen.insert(url).inserted else { continue }
                _ = await PublicImageCache.shared.image(for: url, maxPixelSize: pixels)
            }
        }
        .onChange(of: window.today.id) { selection = nil }
        .onChange(of: window.month) { selection = nil }
        .sensoryFeedback(trigger: action) { old, new in
            guard old == .signing else { return nil }
            if case .failed = new { return PublicHaptics.failure }
            return window.signedToday ? PublicHaptics.success : nil
        }
    }

    private var title: some View {
        Text("HoYoLAB check-in").publicText(PublicType.rowTitleLarge).accessibilityAddTraits(.isHeader)
    }

    private var progress: some View {
        Text("\(window.month) · \(Text(window.count).foregroundStyle(PublicColor.figureDim).fontWeight(.semibold))")
            .publicText(PublicTextStyle(13, tabular: true, color: PublicColor.detail))
            .contentTransition(reduceMotion ? .identity : .numericText())
            .animation(reduceMotion ? nil : PublicMotion.number, value: window.total)
    }

    private func key(_ control: CheckInControl) -> some View {
        let label = typeSize.isAccessibilitySize ? PublicType.keyLabel : PublicTextStyle(14, .bold, maxScale: 1.1)
        return ZStack {
            switch control {
            case .upcoming, .missed:
                Text(control == .missed ? "Missed" : "Upcoming")
                    .publicText(PublicType.keyLabel, color: PublicColor.figureDim)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, minHeight: PublicMetric.key)
                    .accessibilityIdentifier(control == .missed ? "today.checkIn.missed" : "today.checkIn.upcoming")
            case .received:
                HStack(spacing: 6) {
                    Image(systemName: "checkmark").fixedPublicFont(.symbol(14, .bold)).foregroundStyle(PublicColor.up)
                    Text("Claimed")
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .publicKeyReadout(.confirmed, label: label)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(selection == nil ? "Checked in today" : "Claimed")
                .accessibilityIdentifier("today.checkIn.received")
            case .account(let page):
                Button(page == .signIn ? "Sign in" : "Verify") { onAccount?(page) }
                    .buttonStyle(PublicKeyStyle(height: PublicMetric.key, label: label, padding: 16))
                    .minimumScaleFactor(0.75)
                    .disabled(onAccount == nil)
                    .accessibilityHint("Opens HoYoLAB account settings")
                    .accessibilityIdentifier("today.checkIn.\(page.rawValue)")
            case .paused(let reason):
                Text(reason).publicText(PublicType.detail)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity, minHeight: PublicMetric.key)
            case .ready, .retry, .sending:
                // One key holds its press into the request; a second one fading in over it would dip.
                let sending = control == .sending
                let title = sending ? "Checking…" : control == .retry ? "Try again" : "Check in"
                Button { Task { await onSign() } } label: {
                    // The working phase insets both sides for its spinner. This key is too narrow for that, so the
                    // label takes the trailing inset back.
                    Text(title).padding(.trailing, sending ? -20 : 0)
                }
                .buttonStyle(PublicKeyStyle(height: PublicMetric.key, label: label, padding: sending ? 14 : 16,
                                            phase: sending ? .working : .ready))
                .minimumScaleFactor(0.75)
                .disabled(sending)
                .accessibilityLabel(sending ? "Checking in" : title)
                .accessibilityHint(sending ? "" : "Claims today’s HoYoLAB reward")
                .accessibilityIdentifier("today.checkIn.claim")
            }
        }
        .frame(width: typeSize.isAccessibilitySize ? nil : 124)
        .background {
            switch control {
            case .upcoming, .missed, .paused:
                PublicSurface.well(radius: PublicRadius.instrument).resolved(for: sheetSurface).direct
            default: EmptyView()
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .animation(reduceMotion ? nil : PublicMotion.light, value: action)
    }
}

private extension TodayCheckInWindow.Day {
    var accessibilityValue: String {
        let item = reward.map { "\($0.count) \($0.name)" } ?? "Reward unavailable"
        switch state {
        case .complete, .today(signed: true): return "Claimed, \(item)"
        case .upcoming: return "Upcoming, \(item)"
        case .missed: return "Missed, \(item)"
        case .today(signed: false): return item
        }
    }
}

private struct CheckInReward: View {
    static let edge: CGFloat = 44
    let reward: CheckIn.Reward?
    let remoteArt: Bool

    var body: some View {
        HStack(spacing: 6) {
            if let reward {
                PublicRemoteImage(remoteArt ? reward.icon : nil, fit: true,
                                  knownSize: CGSize(width: Self.edge, height: Self.edge)) {
                    Image(systemName: "gift.fill")
                        .fixedPublicFont(.symbol(22, .semibold))
                        .foregroundStyle(PublicColor.detail)
                }
                .frame(width: Self.edge, height: Self.edge)
                Text("×\(TodayFormat.number(reward.count))")
                    .publicText(PublicType.figureCard)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            } else {
                Text("Reward unavailable").publicText(PublicType.detail)
            }
        }
        .frame(maxWidth: .infinity, minHeight: PublicMetric.key, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(reward.map { "\($0.count) \($0.name)" } ?? "Reward unavailable")
    }
}

private struct CheckInSpine: View, Equatable {
    let day: TodayCheckInWindow.Day
    let selected: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.day == rhs.day && lhs.selected == rhs.selected
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("\(day.id)")
                .publicText(PublicTextStyle(12, .bold, tabular: true,
                                            color: selected ? PublicColor.onLit : PublicColor.figureDim, maxScale: 1.25))
            Spacer(minLength: 0)
            Image(systemName: "gift.fill")
                .fixedPublicFont(.symbol(17, .semibold))
                .foregroundStyle(selected ? PublicColor.onLit : PublicColor.detail)
                .frame(width: 26, height: 26)
            Spacer(minLength: 0)
            indicator.accessibilityHidden(true)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .frame(height: 74)
        .publicSurface(selected ? Self.selectedKey : Self.key)
        .padding(.horizontal, 2)
        .contentShape(.rect)
    }

    private static let key = PublicSurface(
        shape: .rounded(10), paints: [.vertical([(0x313338FF, 0), (0x24262AFF, 1)])],
        shadows: [.inset(0, 1, 0, 0, 0xFFFFFF16), .inset(0, -1, 0, 0, 0x00000040), .outer(0, 2, 3, 0, 0x00000040)]
    )
    private static let selectedKey = PublicSurface(
        shape: .rounded(10), paints: [.vertical([(0xFCFCFDFF, 0), (0xE7E9ECFF, 1)])],
        shadows: [.inset(0, 1, 0, 0, 0xFFFFFFB3), .inset(0, -1, 0, 0, 0x0000001A), .outer(0, 2, 3, 0, 0x0000004D)]
    )

    private var indicator: some View {
        ZStack {
            if day.isSigned {
                Image(systemName: "checkmark")
                    .fixedPublicFont(.symbol(13, .heavy))
                    .foregroundStyle(selected ? PublicColor.checkInCheckInk : PublicColor.lampGreen)
                    .transition(reduceMotion ? .opacity : .offset(y: 4).combined(with: .opacity))
            } else if day.state == .missed {
                Image(systemName: "minus").fixedPublicFont(.symbol(12, .bold))
                    .foregroundStyle(selected ? PublicColor.onLit : PublicColor.muted)
            } else {
                Capsule()
                    .fill(day.isToday ? PublicColor.amber : PublicColor.ground.opacity(selected ? 0.22 : 0.75))
                    .strokeBorder(PublicColor.black.opacity(0.65), lineWidth: 0.5)
                    .frame(width: 14, height: 4)
            }
        }
        .frame(height: 13)
        .animation(reduceMotion ? PublicMotion.light : PublicMotion.checkMorph, value: day.isSigned)
    }
}
