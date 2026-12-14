import StationCore
import StationDesignKit
import SwiftUI
#if os(iOS)
import UIKit
#endif

struct TodayAccountCards: Equatable {
    /// Any active pass, its last day included. An expired or missing pass hides the tab.
    let pass: TodayPass?
    let checkIn: TodayCheckInWindow?

    init(in inputs: PublicInputs) {
        pass = TodayPass(in: inputs)
        checkIn = inputs.account.isLinked ? inputs.checkIn.map { TodayCheckInWindow($0, in: inputs) } : nil
    }
}

struct TodayBody: View {
    let board: TodayBoard
    let accountCards: TodayAccountCards
    @Binding var deckMode: PublicHeadTodayStatus.Mode
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation

    var body: some View {
        let inputs = station.inputs
        let channels = TodayBroadcastChannel.channels(in: inputs, activeNow: board.activeNow)
        let broadcastBattery: TodayBroadcastBattery? = if inputs.account.isLinked, let battery = board.battery,
                                                          let source = inputs.today?.battery {
            TodayBroadcastBattery(instrument: TodayBatteryInstrument(battery, source: source, now: inputs.now),
                                  dailies: board.bulbs,
                                  nextDailyReset: inputs.clock.nextDailyReset(after: inputs.now))
        } else {
            nil
        }
        let hasBroadcast = !channels.isEmpty || broadcastBattery != nil
        LazyVStack(alignment: .leading, spacing: 26) {
            if !board.slabs.isEmpty {
                TodayStatusSlab(slabs: board.slabs)
            }
            switch board.connection {
            case .noAccount, .uidOnly:
                TodayLinkSlab(uidOnly: board.connection == .uidOnly)
            default:
                EmptyView()
            }
            if hasBroadcast || accountCards.pass != nil || accountCards.checkIn != nil {
                VStack(spacing: 0) {
                    TodayBroadcastDeck(channels: channels, battery: broadcastBattery, pass: accountCards.pass,
                                       mode: $deckMode, wellPage: wellDebugPage) {
                        navigation.setDetent(.medium, of: .today)
                    }
                    .zIndex(1)
                    if let window = accountCards.checkIn {
                        TodayCheckInRitual(window: window, inputs: inputs, action: station.checkInAction,
                                           debugStage: checkInDebugStage, onSign: station.signCheckIn)
                            .padding(.top, hasBroadcast || accountCards.pass != nil ? 12 : 0)
                            .zIndex(2)
                    }
                }
            }
            switch board.needsYou {
            case .rows(let rows):
                let visible = accountCards.checkIn != nil ? rows.filter { row in
                    if case .checkIn = row { false } else { true }
                } : rows
                if !visible.isEmpty { TodayNeedsYou(rows: visible) }
            case .calm: TodayCalmLine()
            case .hidden: EmptyView()
            }
            if let week = board.thisWeek {
                TodayThisWeek(week: week)
            }
            TodayActiveNow(board: board)
        }
        // The spec stands the deck 16 below the head, at y 150 on a 402 pt phone.
        .padding(EdgeInsets(top: 16, leading: PublicMetric.gutter, bottom: 40, trailing: PublicMetric.gutter))
        .sensoryFeedback(trigger: station.checkInAction) { old, new in
            guard old == .signing else { return nil }
            if new == .idle {
                return accountCards.checkIn != nil ? nil : PublicHaptics.success
            }
            return PublicHaptics.failure
        }
    }

    private var checkInDebugStage: String? {
        #if DEBUG
        navigation.extras(of: .today)["checkInStage"]
        #else
        nil
        #endif
    }

    private var wellDebugPage: TodayPassWell.Page {
        #if DEBUG
        navigation.extras(of: .today)["well"] == "calendar" ? .calendar : .stats
        #else
        .stats
        #endif
    }
}

private struct TodayStatusSlab: View {
    let slabs: [TodayBoard.Slab]
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(slabs.enumerated()), id: \.offset) { index, slab in
                if index > 0 { TodayHairline() }
                row(slab)
            }
        }
        .publicSurface(.slab())
    }

    @ViewBuilder private func row(_ slab: TodayBoard.Slab) -> some View {
        let format = TodayFormat(), now = station.inputs.now
        switch slab {
        case .patchMaintenance(let backAt):
            TodaySlabRow(title: "Patch maintenance", detail: "Game back at about \(format.time(backAt))", chevron: false) {
                TodayMetalSocket(symbol: "wrench.adjustable")
            } trailing: {
                let left = TodayFormat.hoursMinutes(backAt.timeIntervalSince(now))
                VStack(alignment: .trailing, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        PublicFigure(left.hours, unit: " h ", style: Self.figure, unitStyle: Self.unit)
                        PublicFigure(left.minutes, unit: " m", style: Self.figure, unitStyle: Self.unit)
                    }
                    Text("left").publicText(PublicTextStyle(12, color: PublicColor.muted))
                }
                .accessibilityElement(children: .combine)
            }
        case .signedOut(let from):
            TodaySlabRow(title: "HoYoLAB signed out",
                         detail: from.map { "Estimating from \(format.time($0))" } ?? "Nothing read yet", chevron: false) {
                TodayMetalSocket(symbol: "person")
            } trailing: {
                LitKey("Sign in again", compact: true) { navigation.present(.accountPage(.signIn), on: .today) }
            }
        case .verify(let since):
            TodaySlabRow(title: "HoYoLAB check", detail: "Reads paused since \(format.time(since))", chevron: false) {
                TodayMetalSocket(symbol: "checkmark.shield")
            } trailing: {
                LitKey("Verify", compact: true) { navigation.present(.accountPage(.verify), on: .today) }
            }
        case .chroniclePrivate(let since):
            VStack(alignment: .leading, spacing: 0) {
                TodaySlabRow(title: "Battle Chronicle private", detail: "Reads paused since \(format.time(since))", chevron: false) {
                    TodayMetalSocket(symbol: "lock")
                } trailing: {
                    LitKey("Open HoYoLAB", compact: true) { navigation.present(.accountPage(.verify), on: .today) }
                }
                HStack(spacing: 10) {
                    Text("Enable public game records in HoYoLAB Battle Chronicle Settings, then try again.")
                        .publicText(PublicTextStyle(12.5, color: PublicColor.muted))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    MetalKey("Try again", compact: true) { Task { await station.retryReads() } }
                }
                .padding(EdgeInsets(top: 0, leading: 16, bottom: 14, trailing: 16))
            }
        }
    }

    static let figure = PublicTextStyle(16, .bold, expanded: true, tabular: true, maxScale: 1.3)
    static let unit = PublicTextStyle(12, .medium, expanded: true, color: PublicColor.muted)
}

private struct TodayLinkSlab: View {
    let uidOnly: Bool
    @Environment(PublicNavigation.self) private var navigation

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                HStack(spacing: 5) {
                    ForEach(0..<4, id: \.self) { index in
                        if index > 0 {
                            RoundedRectangle(cornerRadius: PublicRadius.tick).fill(PublicColor.unlit).frame(width: 14, height: 2)
                        }
                        PublicBulbLamp(lit: false)
                    }
                }
                .accessibilityHidden(true)
                Text("Battery, dailies and endgame light up once you sign in.")
                    .publicText(PublicTextStyle(13, color: PublicColor.muted))
                    .lineSpacing(1.5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14))
            .frame(maxWidth: .infinity, alignment: .leading)
            .publicSurface(.well(radius: 14))
            VStack(alignment: .leading, spacing: 4) {
                Text("Sign in with HoYoLAB").publicText(PublicType.sheetTitle).padding(.vertical, 1)
                Text(uidOnly ? "Your UID shows its showcase agents. Signing in reads the rest."
                     : "Stays on this phone. A UID alone shows your showcase agents.")
                    .publicText(PublicType.detail)
                    .lineSpacing(2.5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 2)
            HStack(spacing: 10) {
                if !uidOnly {
                    MetalKey("Add a UID", fillsWidth: true) { navigation.present(.accountPage(.uid), on: .today) }
                }
                LitKey("Sign in", fillsWidth: true) { navigation.present(.accountPage(.signIn), on: .today) }
            }
        }
        .padding(EdgeInsets(top: 18, leading: 16, bottom: 16, trailing: 16))
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(.slab())
    }
}

private struct TodayNeedsYou: View {
    let rows: [TodayBoard.NeedsYou]
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.openURL) private var openURL
    @Environment(\.publicLinkScheme) private var linkScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TodaySectionHeader("Needs you")
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element) { index, row in
                    if index > 0 { TodayHairline() }
                    self.row(row)
                }
            }
            .publicSurface(.slab())
        }
    }

    @ViewBuilder private func row(_ row: TodayBoard.NeedsYou) -> some View {
        let format = TodayFormat(), now = station.inputs.now
        switch row {
        case .batteryNearCap(let current, let max, let fullAt):
            let left = TodayFormat.closesIn(fullAt.timeIntervalSince(now))
            Button { navigation.setDetent(.medium, of: .today) } label: {
                TodaySlabRow(title: "Battery near cap", detail: "\(current) of \(max) · full at \(format.time(fullAt))",
                             chevron: true) {
                    TodayMetalSocket(symbol: "battery.75percent", tint: PublicColor.amber)
                } trailing: {
                    TodayRowFigure(value: left.value, unit: left.unit, caption: "to full", urgent: true)
                }
            }
            .buttonStyle(TodayRowButtonStyle())
        case .endgame(let deadline):
            let left = TodayFormat.closesIn(deadline.closes.timeIntervalSince(now))
            Button { openURL(PublicLink.url(to: .endgame, scheme: linkScheme)) } label: {
                TodaySlabRow(title: TodayFormat.endgameName(deadline), detail: TodayFormat.endgameDetail(deadline),
                             chevron: true) {
                    TodayCRTSocket(art: nil, symbol: deadline.symbol)
                } trailing: {
                    TodayRowFigure(value: left.value, unit: left.unit, caption: "left", urgent: true)
                }
            }
            .buttonStyle(TodayRowButtonStyle())
        case .event(let event):
            let left = TodayFormat.closesIn(event.ends.timeIntervalSince(now))
            Button { navigation.present(.event(event.id), on: .today) } label: {
                TodaySlabRow(title: event.name, detail: "Not claimed yet", chevron: true) {
                    TodayCRTSocket(art: event.cover, symbol: "sparkles.tv")
                } trailing: {
                    TodayRowFigure(value: left.value, unit: left.unit, caption: "left", urgent: true)
                }
            }
            .buttonStyle(TodayRowButtonStyle())
        case .checkIn(_, let resetsAt):
            let reset = format.hour(resetsAt).split(separator: " ", maxSplits: 1).map(String.init)
            let failed = if case .failed = station.checkInAction { true } else { false }
            Button { Task { await station.signCheckIn() } } label: {
                TodaySlabRow(title: "HoYoLAB check-in",
                             detail: failed ? "Didn't go through. Tap to try again." : "Today's reward not claimed",
                             detailColor: failed ? PublicColor.down : PublicColor.muted, chevron: true) {
                    TodayMetalSocket(symbol: "calendar.badge.checkmark")
                } trailing: {
                    if station.checkInAction == .signing {
                        ProgressView().frame(width: 52, alignment: .trailing)
                    } else {
                        TodayRowFigure(value: reset.first ?? "", unit: reset.count > 1 ? " \(reset[1])" : "", caption: "reset")
                    }
                }
            }
            .buttonStyle(TodayRowButtonStyle())
            .disabled(station.checkInAction == .signing)
            .accessibilityHint("Checks in on HoYoLAB")
        }
    }
}

private extension PublicEndgameDeadline {
    var symbol: String {
        switch mode {
        case .deadlyAssault: "flame"
        case .shiyuDefense: "shield.lefthalf.filled"
        }
    }
}

private let todayWellRadius: CGFloat = 16

private struct TodayCalmLine: View {
    var body: some View {
        HStack(spacing: 12) {
            PublicBulbLamp(lit: true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Nothing needs you").publicText(PublicType.rowTitle)
                Text("Dailies done. Nothing closes within a day.").publicText(PublicTextStyle(13, color: PublicColor.muted))
            }
        }
        .padding(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(.well(radius: todayWellRadius))
        .accessibilityElement(children: .combine)
    }
}

private struct TodayThisWeek: View {
    let week: TodayBoard.ThisWeek
    @Environment(PublicStation.self) private var station
    #if os(iOS)
    @State private var menuPressed = false
    #endif

    var body: some View {
        let format = TodayFormat()
        VStack(alignment: .leading, spacing: 10) {
            TodaySectionHeader("This week", trailing: trailing(format))
            VStack(spacing: 0) {
                notoriousHunt
                if let ridu = week.ridu {
                    TodayHairline(inset: 16)
                    TodayWeekRow(title: "Ridu Weekly",
                                 detail: week.riduNextReward.map { "Next reward at \(TodayFormat.number($0))" } ?? "Every reward in",
                                 value: ridu.current, max: ridu.max, meter: .bar)
                }
                if let lostVoid = week.lostVoid {
                    TodayHairline(inset: 16)
                    TodayWeekRow(title: "Lost Void bounty", detail: "Bounty commissions", value: lostVoid.current,
                                 max: lostVoid.max, meter: .segments)
                }
            }
            .clipShape(.rect(cornerRadius: todayWellRadius, style: .circular))
            .publicSurface(.well(radius: todayWellRadius))
        }
    }

    /// Picks this week's free clears from a pop-up menu. On iOS the menu hangs off a clear UIKit button over the row,
    /// because a SwiftUI `Menu` in the page redraws the weekly rows and header on every frame of a scroll.
    @ViewBuilder private var notoriousHunt: some View {
        let hunt = week.notoriousHunt
        let detail = "\(hunt.max) free clears a week"
        let row = TodayWeekRow(title: "Notorious Hunt", detail: detail, value: hunt.current, max: hunt.max,
                               meter: .segments)
        #if os(iOS)
        row
            .background(PublicColor.white.opacity(menuPressed ? 0.04 : 0))
            .animation(PublicMotion.press, value: menuPressed)
            .accessibilityHidden(true)
            .overlay {
                TodayCountMenu(max: hunt.max, pressed: $menuPressed,
                               accessibilityLabel: "Notorious Hunt",
                               accessibilityValue: "\(hunt.current) of \(hunt.max). \(detail)",
                               accessibilityHint: "Sets this week's free clears", selection: clears)
            }
        #else
        Menu {
            Picker("Free clears this week", selection: clears) {
                ForEach((0...hunt.max).reversed(), id: \.self) { count in
                    Text("\(count) of \(hunt.max)").tag(count)
                }
            }
        } label: {
            row
        }
        .buttonStyle(TodayRowButtonStyle())
        .accessibilityHint("Sets this week's free clears")
        #endif
    }

    private func trailing(_ format: TodayFormat) -> Text {
        if let asOf = week.asOf { return Text("As of \(format.time(asOf))") }
        let span = TodayFormat.span(week.resetsAt.timeIntervalSince(station.inputs.now))
        return Text("Resets \(format.weekdayTime(week.resetsAt)) · \(Text(span).foregroundStyle(PublicColor.figureDim))")
    }

    private var clears: Binding<Int> {
        Binding(get: { week.notoriousHunt.current },
                set: { count in Task { await station.setNotoriousHuntClears(count) } })
    }
}

#if os(iOS)
/// A clear button that opens a single-choice menu of counts, highest first, and reports when it is held.
private struct TodayCountMenu: UIViewRepresentable {
    let max: Int
    @Binding var pressed: Bool
    let accessibilityLabel: String
    let accessibilityValue: String
    let accessibilityHint: String
    @Binding var selection: Int

    func makeUIView(context: Context) -> Button {
        let button = Button(type: .custom)
        button.showsMenuAsPrimaryAction = true
        return button
    }

    func updateUIView(_ button: Button, context: Context) {
        button.onHighlight = { highlighted in
            if pressed != highlighted { pressed = highlighted }
        }
        let options = (0...max).reversed().map { count in
            UIAction(title: "\(count) of \(max)", state: count == selection ? .on : .off) { _ in selection = count }
        }
        button.menu = UIMenu(options: [.displayInline, .singleSelection], children: options)
        button.accessibilityLabel = accessibilityLabel
        button.accessibilityValue = accessibilityValue
        button.accessibilityHint = accessibilityHint
    }

    final class Button: UIButton {
        var onHighlight: (Bool) -> Void = { _ in }

        override var isHighlighted: Bool {
            didSet { if isHighlighted != oldValue { onHighlight(isHighlighted) } }
        }
    }
}
#endif

private struct TodayWeekRow: View {
    enum Meter { case segments, bar }

    let title: String
    let detail: String
    let value: Int
    let max: Int
    let meter: Meter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).publicText(PublicType.rowTitle).lineLimit(1)
                Text(detail).publicText(PublicTextStyle(13, tabular: true, color: PublicColor.muted)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 6) {
                PublicFigure(TodayFormat.number(value), unit: " of \(TodayFormat.number(max))",
                             style: PublicTextStyle(17, .bold, expanded: true, tracking: -0.02, tabular: true, maxScale: 1.3),
                             unitStyle: PublicType.unitSmall)
                switch meter {
                case .segments: PublicSegments(lit: value, of: max)
                case .bar: PublicBar(max > 0 ? Double(value) / Double(max) : 0)
                }
            }
            .frame(width: 120, alignment: .trailing)
            .animation(PublicMotion.unlessReduced(PublicMotion.number, reduceMotion), value: value)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 64)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(value) of \(max). \(detail)")
    }
}
