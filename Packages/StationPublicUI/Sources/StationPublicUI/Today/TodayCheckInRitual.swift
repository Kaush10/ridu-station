import StationCore
import StationDesignKit
import SwiftUI

struct TodayCheckInWindow: Equatable {
    nonisolated struct Day: Identifiable, Equatable {
        enum State: Equatable {
            case complete
            case today(signed: Bool)
            case upcoming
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
    let total: Int
    let blocked: HoYoLABError?
    let today: Day
    var signedToday: Bool { today.isSigned }

    var count: String { total == 1 ? "1 day" : "\(total) days" }

    func selected(_ id: Int?) -> Day {
        days.first { $0.id == id } ?? today
    }

    init(_ checkIn: CheckIn, in inputs: PublicInputs) {
        let date = inputs.clock.day(containing: inputs.now)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = inputs.region.timeZone
        calendar.locale = Locale(identifier: "en_US")
        month = calendar.monthSymbols[date.month - 1]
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
            return Day(id: slot + 1, state: slot < index ? .complete : .upcoming, reward: reward)
        }
        switch inputs.gate {
        case .paused(let error, _): blocked = error
        case .retryLater(let error, let date) where date > inputs.now: blocked = error
        default: blocked = nil
        }
    }
}

enum CheckInControl: Equatable {
    case ready, sending, received, retry, paused(String), back

    init(window: TodayCheckInWindow, action: CheckInAction, selection: Int?) {
        if !window.selected(selection).isToday { self = .back }
        else if window.signedToday { self = .received }
        else if action == .signing { self = .sending }
        else if let reason = window.blocked {
            self = switch reason {
            case .captchaRequired: .paused("Verify HoYoLAB")
            case .sessionExpired: .paused("Sign in again")
            case .chroniclePrivate: .paused("Private Chronicle")
            case .offline: .paused("Offline")
            case .maintenance: .paused("Maintenance")
            default: .paused("Try later")
            }
        } else if case .failed = action { self = .retry }
        else { self = .ready }
    }
}

struct TodayCheckInRitual: View {
    let window: TodayCheckInWindow
    var action: CheckInAction = .idle
    let onSign: () async -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selection: Int?

    private var control: CheckInControl {
        CheckInControl(window: window, action: action, selection: selection)
    }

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

            HStack(spacing: 0) {
                ForEach(window.days) { day in
                    CheckInSpine(day: day, selected: day.id == (selection ?? window.today.id),
                                 sending: day.isToday && action == .signing) {
                        selection = day.isToday || selection == day.id ? nil : day.id
                    }
                }
            }
            .disabled(action == .signing)
            .padding(.horizontal, 4)
            .padding(.vertical, 7)
            .publicSurface(.well(radius: 16))
            .sensoryFeedback(PublicHaptics.selection, trigger: selection)

            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 8))
            layout {
                receipt
                key
            }
            .padding(.horizontal, 4)
        }
        .padding(.horizontal, 12)
        .padding(.top, 15)
        .padding(.bottom, 12)
        .publicSurface(.slab(shape: .continuous(28)))
        .onChange(of: window.today.id) { selection = nil }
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

    private var receipt: some View {
        let day = window.selected(selection)
        let label = switch day.state {
        case .complete: "Day \(day.id) · Collected"
        case .upcoming: "Day \(day.id) · Upcoming"
        case .today: control == .retry ? "Check-in failed" : "Today’s reward"
        }
        return VStack(alignment: .leading, spacing: 3) {
            Text(label).publicText(PublicType.detail, color: control == .retry ? PublicColor.down : PublicColor.detail)
            if let reward = day.reward {
                Text("\(reward.name) \(Text("×\(TodayFormat.number(reward.count))").foregroundStyle(PublicColor.figureDim))")
                    .publicText(PublicType.rowTitle)
                    .minimumScaleFactor(0.88)
            } else {
                Text("Reward unavailable").publicText(PublicType.rowTitle)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, minHeight: PublicMetric.key, alignment: .leading)
        .accessibilityElement(children: .combine)
        .contentTransition(.opacity)
        .animation(PublicMotion.light, value: day.id)
    }

    private var key: some View {
        ZStack {
            switch control {
            case .back:
                Button("Today") { selection = nil }
                    .buttonStyle(.publicKey(.metal, fillsWidth: true))
                    .accessibilityIdentifier("today.checkIn.return")
            case .received:
                HStack(spacing: 6) {
                    Image(systemName: "checkmark").fixedPublicFont(.symbol(14, .bold)).foregroundStyle(PublicColor.up)
                    Text("Claimed").publicText(PublicType.keyLabel)
                }
                .frame(maxWidth: .infinity, minHeight: PublicMetric.key)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Checked in today")
                .accessibilityIdentifier("today.checkIn.received")
                .transition(reduceMotion ? .opacity : .scale(scale: 0.94).combined(with: .opacity))
            case .paused(let reason):
                Text(reason).publicText(PublicType.detail)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity, minHeight: PublicMetric.key)
            case .sending:
                ProgressView().controlSize(.small)
                    .frame(maxWidth: .infinity, minHeight: PublicMetric.key)
                    .accessibilityLabel("Checking in")
            case .ready, .retry:
                Button(control == .retry ? "Retry" : "Check in") { Task { await onSign() } }
                    .buttonStyle(.publicKey(.lit, fillsWidth: true))
                    .accessibilityHint("Claims today’s HoYoLAB reward")
                    .accessibilityIdentifier("today.checkIn.claim")
            }
        }
        .frame(width: typeSize.isAccessibilitySize ? nil : 114)
        .publicSurface(.well(radius: 22))
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .animation(reduceMotion ? PublicMotion.light : PublicMotion.tabSnap, value: control)
    }
}

private struct CheckInSpine: View {
    let day: TodayCheckInWindow.Day
    let selected: Bool
    let sending: Bool
    let select: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: select) {
            VStack(spacing: 0) {
                Text("\(day.id)")
                    .publicText(PublicTextStyle(12, .bold, tabular: true,
                                                color: selected ? PublicColor.onLit : PublicColor.figureDim, maxScale: 1.25))
                Spacer(minLength: 0)
                CheckInRewardGlyph(name: day.reward?.name, selected: selected)
                    .frame(width: 26, height: 26)
                    .opacity(day.isSigned && !selected ? 0.72 : 1)
                Spacer(minLength: 0)
                indicator.accessibilityHidden(true)
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .frame(height: 74)
            .background {
                Self.spine.equatable()
                Self.satin.equatable().opacity(selected ? 1 : 0)
            }
            .offset(y: reduceMotion ? 0 : sending ? 2 : selected ? -2 : 0)
            .animation(reduceMotion ? PublicMotion.light : PublicMotion.tabSnap, value: selected)
            .animation(reduceMotion ? nil : PublicMotion.land, value: sending)
            .keyframeAnimator(initialValue: 1.0, trigger: day.isToday && day.isSigned) { [reduceMotion] face, scale in
                face.scaleEffect(y: reduceMotion ? 1 : scale, anchor: .bottom)
            } keyframes: { _ in
                CubicKeyframe(0.955, duration: 0.065)
                SpringKeyframe(1, duration: 0.27, spring: Spring(response: 0.22, dampingRatio: 0.68))
            }
            .padding(.horizontal, 2)
            .contentShape(.rect)
        }
        .buttonStyle(CheckInPress())
        .accessibilityLabel(day.isToday ? "Day \(day.id), today" : "Day \(day.id)")
        .accessibilityValue(accessibilityValue)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityRemoveTraits(selected ? [] : .isSelected)
        .accessibilityHint("Shows reward details")
    }

    private var indicator: some View {
        ZStack {
            if day.isSigned {
                Image(systemName: "checkmark")
                    .fixedPublicFont(.symbol(13, .heavy))
                    .foregroundStyle(selected ? PublicColor.checkInCheckInk : PublicColor.lampGreen)
                    .transition(reduceMotion ? .opacity : .offset(y: 4).combined(with: .opacity))
            } else {
                (day.isToday ? LipTone.amber : LipTone.unlit).lamp.equatable().frame(width: 14, height: 3)
            }
        }
        .frame(height: 13)
        .animation(reduceMotion ? PublicMotion.light : PublicMotion.checkMorph, value: day.isSigned)
    }

    private var accessibilityValue: String {
        let reward = day.reward.map { "\($0.count) \($0.name)" } ?? "Reward unavailable"
        return day.isSigned ? "Collected, \(reward)" : reward
    }

    private static let satin = PublicSurface.litKey(shape: .rounded(10))
    private static let spine = PublicSurface.metalKey(shape: .rounded(10))
}

private struct CheckInPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.publicPressed(configuration.isPressed, release: PublicMotion.tabSnap)
    }
}

private struct CheckInRewardGlyph: View {
    let name: String?
    let selected: Bool

    var body: some View {
        switch name?.lowercased() {
        case "polychrome":
            PolychromeGlyph()
        case "denny", "dennies":
            ZStack {
                Circle().fill(.linearGradient(colors: [PublicColor.passYellow, PublicColor.amber],
                                              startPoint: .topLeading, endPoint: .bottomTrailing))
                Circle().strokeBorder(PublicColor.onLit, lineWidth: 1.5)
                Circle().strokeBorder(PublicColor.onLit.opacity(0.45), lineWidth: 1).padding(3)
                Image(systemName: "d.circle.fill").fixedPublicFont(.symbol(15, .bold))
                    .foregroundStyle(PublicColor.passStubInk)
            }.frame(width: 23, height: 23)
        case let name? where name.contains("investigator log"):
            cartridge("person.text.rectangle.fill", color: PublicColor.logBlue)
        case let name? where name.contains("w-engine"):
            cartridge("bolt.fill", color: PublicColor.supplyViolet)
        default:
            Image(systemName: name == nil ? "gift" : "gift.fill")
                .fixedPublicFont(.symbol(17, .semibold))
                .foregroundStyle(selected ? PublicColor.onLit : PublicColor.detail)
        }
    }

    private func cartridge(_ symbol: String, color: Color) -> some View {
        VStack(spacing: 2) {
            Capsule().fill(PublicColor.onLit).frame(width: 10, height: 2)
            Image(systemName: symbol).fixedPublicFont(.symbol(10, .bold))
                .foregroundStyle(PublicColor.onLit)
            Capsule().fill(PublicColor.onLit).frame(width: 12, height: 2)
        }
        .frame(width: 18, height: 23)
        .background(.linearGradient(colors: [PublicColor.white, color, color.opacity(0.8)],
                                    startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: .rect(cornerRadius: PublicRadius.reward))
        .overlay { RoundedRectangle(cornerRadius: PublicRadius.reward).strokeBorder(PublicColor.onLit, lineWidth: 1.3) }
        .rotationEffect(.degrees(-9))
    }
}
