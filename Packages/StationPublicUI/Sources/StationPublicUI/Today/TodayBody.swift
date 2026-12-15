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
    let channels: [TodayBroadcastChannel]
    let broadcastBattery: TodayBroadcastBattery?
    let codes: TodayCodesCard?
    let now: Date
    let uid: GameUID?
    let isReading: Bool
    @Binding var deckMode: PublicHeadTodayStatus.Mode
    @Environment(PublicNavigation.self) private var navigation

    var body: some View {
        let hasBroadcast = !channels.isEmpty || broadcastBattery != nil
        VStack(alignment: .leading, spacing: 26) {
            if !board.slabs.isEmpty {
                TodayStatusSlab(slabs: board.slabs, now: now)
            }
            switch board.connection {
            case .noAccount, .uidOnly:
                TodayLinkSlab(uidOnly: board.connection == .uidOnly).equatable()
            case .reading where isReading && broadcastBattery == nil:
                TodayReadingSlab()
            default:
                EmptyView()
            }
            if hasBroadcast || accountCards.pass != nil || accountCards.checkIn != nil {
                VStack(spacing: 0) {
                    TodayBroadcastDeck(channels: channels, battery: broadcastBattery, pass: accountCards.pass,
                                       now: now, mode: $deckMode, wellPage: wellDebugPage) {
                        navigation.setDetent(.medium, of: .today)
                    }
                    .zIndex(1)
                    if let window = accountCards.checkIn {
                        TodayCheckInCard(window: window).equatable()
                            .id(uid)
                            .padding(.top, hasBroadcast || accountCards.pass != nil ? 12 : 0)
                            .zIndex(2)
                    }
                }
            }
            if !board.needsYou.isEmpty {
                TodayNeedsYou(rows: board.needsYou, now: now).equatable()
                    .transformPreference(PublicRemoteImagePending.self) { $0 = 0 }
            }
            if let week = board.thisWeek {
                TodayThisWeek(week: week, now: now).equatable()
            }
            TodayActiveNow(active: board.activeNow, codes: codes, now: now).equatable()
                .transformPreference(PublicRemoteImagePending.self) { $0 = 0 }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // The spec stands the deck 16 below the head, at y 150 on a 402 pt phone.
        .padding(EdgeInsets(top: 16, leading: PublicMetric.gutter, bottom: 40, trailing: PublicMetric.gutter))
    }

    private var wellDebugPage: TodayPassWell.Page {
        #if DEBUG
        navigation.extras(of: .today)["well"] == "calendar" ? .calendar : .stats
        #else
        .stats
        #endif
    }
}

private struct TodayReadingSlab: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                PublicLoadingIndicator("Reading Today")
                PublicLoadingLine(width: 112)
                Spacer()
                PublicLoadingLine(width: 48)
            }
            HStack(spacing: 6) {
                ForEach(0..<4) { _ in PublicLoadingLine(height: 22) }
            }
            .padding(10)
            .background { PublicMorphSurface(TodaySurfaces.well16) }
        }
        .padding(16)
        .background { TodaySurfaces.slabBacking }
        .accessibilityElement(children: .combine)
    }
}

private struct TodayCheckInCard: View, @MainActor Equatable {
    let window: TodayCheckInWindow
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.window == rhs.window
    }

    var body: some View {
        TodayCheckInRitual(window: window, action: station.checkInAction, onAccount: { page in
            navigation.present(.accountPage(page), on: .today)
        }, onSign: station.signCheckIn)
    }
}

private struct TodayStatusSlab: View {
    let slabs: [TodayBoard.Slab]
    let now: Date
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(slabs.enumerated()), id: \.offset) { index, slab in
                if index > 0 { TodayHairline() }
                row(slab)
            }
        }
        .background { TodaySurfaces.slabBacking }
    }

    @ViewBuilder private func row(_ slab: TodayBoard.Slab) -> some View {
        switch slab {
        case .patchMaintenance(let backAt):
            let format = TodayFormat()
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
        case .signedOut:
            TodaySlabRow(title: "HoYoLAB signed out",
                         detail: "Sign in to refresh your progress.", chevron: false) {
                TodayMetalSocket(symbol: "person")
            } trailing: {
                LitKey("Sign in again", compact: true) { navigation.present(.accountPage(.signIn), on: .today) }
            }
        case .verify:
            TodaySlabRow(title: "HoYoLAB check", detail: "Verify to refresh your progress.", chevron: false) {
                TodayMetalSocket(symbol: "checkmark.shield")
            } trailing: {
                LitKey("Verify", compact: true) { navigation.present(.accountPage(.verify), on: .today) }
            }
        case .chroniclePrivate:
            VStack(alignment: .leading, spacing: 0) {
                TodaySlabRow(title: "Battle Chronicle private", detail: "Game records are hidden.", chevron: false) {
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

private struct TodayLinkSlab: View, @MainActor Equatable {
    let uidOnly: Bool
    @Environment(PublicNavigation.self) private var navigation

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.uidOnly == rhs.uidOnly
    }

    var body: some View {
        StationGlyphCard(systemName: "person.text.rectangle", minimumDisplay: 104,
                         title: uidOnly ? "Connect HoYoLAB" : "Welcome, Proxy",
                         message: uidOnly
                             ? "Sign in for Battery, daily tasks and the rest of your roster."
                             : "Sign in for Battery and daily tasks, or add a UID to see your public showcase.") {
            HStack(spacing: 10) {
                if !uidOnly {
                    MetalKey("Add a UID", fillsWidth: true) { navigation.present(.accountPage(.uid), on: .today) }
                }
                LitKey("Sign in", fillsWidth: true) { navigation.present(.accountPage(.signIn), on: .today) }
            }
        }
    }
}

struct TodayNeedsYou: View, @MainActor Equatable {
    struct Row: Identifiable, Equatable {
        enum Socket: Equatable {
            case metal(symbol: String, tint: Color)
            case crt(art: URL?, symbol: String)
        }

        enum Action: Equatable {
            case battery
            case endgame
            case event(String)
        }

        let id: TodayBoard.NeedsYou
        let title: String
        let detail: String
        let value: String
        let unit: String
        let caption: String
        let socket: Socket
        let action: Action
    }

    let items: [Row]
    @State private var openings = 0
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.openURL) private var openURL
    @Environment(\.publicLinkScheme) private var linkScheme

    init(rows: [TodayBoard.NeedsYou], now: Date) {
        var format: TodayFormat?
        items = rows.map { row in
            switch row {
            case .batteryNearCap(let current, let max, let fullAt):
                let clock = format ?? TodayFormat()
                format = clock
                let left = TodayFormat.closesIn(fullAt.timeIntervalSince(now))
                return Row(id: row, title: "Battery near cap",
                           detail: "\(current) of \(max) · full at \(clock.time(fullAt))",
                           value: left.value, unit: left.unit, caption: "to full",
                           socket: .metal(symbol: "battery.75percent", tint: PublicColor.amber),
                           action: .battery)
            case .endgame(let deadline):
                let left = TodayFormat.closesIn(deadline.closes.timeIntervalSince(now))
                return Row(id: row, title: TodayFormat.endgameName(deadline),
                           detail: TodayFormat.endgameDetail(deadline),
                           value: left.value, unit: left.unit, caption: "left",
                           socket: .crt(art: nil, symbol: deadline.symbol),
                           action: .endgame)
            case .event(let event):
                let left = TodayFormat.closesIn(event.ends.timeIntervalSince(now))
                return Row(id: row, title: event.name, detail: "Not claimed yet",
                           value: left.value, unit: left.unit, caption: "left",
                           socket: .crt(art: event.cover, symbol: "sparkles.tv"),
                           action: .event(event.id))
            }
        }
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.items == rhs.items
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TodaySectionHeader("Needs you")
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, row in
                    if index > 0 { TodayHairline() }
                    self.row(row)
                }
            }
            .background { TodaySurfaces.slabBacking }
        }
        .sensoryFeedback(PublicHaptics.glassKey, trigger: openings)
    }

    private func row(_ row: Row) -> some View {
        Button {
            openings += 1
            switch row.action {
            case .battery:
                navigation.setDetent(.medium, of: .today)
            case .endgame:
                openURL(PublicLink.url(to: .endgame, scheme: linkScheme))
            case .event(let id):
                navigation.present(.event(id), on: .today)
            }
        } label: {
            TodaySlabRow(title: row.title, detail: row.detail, chevron: true) {
                switch row.socket {
                case .metal(let symbol, let tint):
                    TodayMetalSocket(symbol: symbol, tint: tint).equatable()
                case .crt(let art, let symbol):
                    TodayCRTSocket(art: art, symbol: symbol).equatable()
                }
            } trailing: {
                TodayRowFigure(value: row.value, unit: row.unit, caption: row.caption, urgent: true).equatable()
            }
        }
        .buttonStyle(TodayRowButtonStyle())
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

struct TodayThisWeek: View, @MainActor Equatable {
    private let radius: CGFloat = 16
    let week: TodayBoard.ThisWeek
    let resetWeekdayTime: String
    let resetSpan: String

    init(week: TodayBoard.ThisWeek, now: Date) {
        self.week = week
        resetWeekdayTime = TodayFormat().weekdayTime(week.resetsAt)
        resetSpan = TodayFormat.span(week.resetsAt.timeIntervalSince(now))
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.week == rhs.week && lhs.resetWeekdayTime == rhs.resetWeekdayTime && lhs.resetSpan == rhs.resetSpan
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TodaySectionHeader("This week", trailing: trailing)
            VStack(spacing: 0) {
                TodayNotoriousHuntRow(hunt: week.notoriousHunt).equatable()
                if let ridu = week.ridu {
                    TodayHairline(inset: 16)
                    TodayWeekRow(title: "Ridu Weekly",
                                 detail: week.riduNextReward.map { "Next reward at \(TodayFormat.number($0))" } ?? "Every reward in",
                                 value: ridu.current, max: ridu.max, meter: .bar)
                        .equatable()
                }
                if let lostVoid = week.lostVoid {
                    TodayHairline(inset: 16)
                    TodayWeekRow(title: "Lost Void bounty", detail: "Bounty commissions", value: lostVoid.current,
                                 max: lostVoid.max, meter: .segments)
                        .equatable()
                }
            }
            .clipShape(.rect(cornerRadius: radius, style: .circular))
            .background { PublicMorphSurface(TodaySurfaces.well16) }
        }
    }

    private var trailing: Text {
        Text("Resets \(resetWeekdayTime) · \(Text(resetSpan).foregroundStyle(PublicColor.figureDim))")
    }
}

/// Picks this week's free clears from a pop-up menu. Isolated in its own view so press-highlight state never redraws
/// the rest of This week. On iOS the menu hangs off a clear UIKit button over the row, because a SwiftUI `Menu` in the
/// page redraws the weekly rows and header on every frame of a scroll.
private struct TodayNotoriousHuntRow: View, @MainActor Equatable {
    let hunt: TodayBoard.Progress
    @Environment(PublicStation.self) private var station
    #if os(iOS)
    @State private var menuPressed = false
    #endif

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.hunt == rhs.hunt
    }

    var body: some View {
        let detail = "\(hunt.max) free clears a week"
        let row = TodayWeekRow(title: "Notorious Hunt", detail: detail, value: hunt.current, max: hunt.max,
                               meter: .segments)
            .equatable()
        #if os(iOS)
        row
            .background(PublicColor.white.opacity(menuPressed ? 0.04 : 0))
            .animation(PublicMotion.press, value: menuPressed)
            .accessibilityHidden(true)
            .overlay {
                TodayCountMenu(max: hunt.max, selection: hunt.current, pressed: $menuPressed,
                               accessibilityLabel: "Notorious Hunt",
                               accessibilityValue: "\(hunt.current) of \(hunt.max). \(detail)",
                               accessibilityHint: "Sets this week's free clears") { count in
                    Task { await station.setNotoriousHuntClears(count) }
                }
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

    #if !os(iOS)
    private var clears: Binding<Int> {
        Binding(get: { hunt.current },
                set: { count in Task { await station.setNotoriousHuntClears(count) } })
    }
    #endif
}

#if os(iOS)
/// A clear button that opens a single-choice menu of counts, highest first, and reports when it is held.
private struct TodayCountMenu: UIViewRepresentable {
    let max: Int
    let selection: Int
    @Binding var pressed: Bool
    let accessibilityLabel: String
    let accessibilityValue: String
    let accessibilityHint: String
    let onSelect: (Int) -> Void

    func makeUIView(context: Context) -> Button {
        let button = Button(type: .custom)
        button.showsMenuAsPrimaryAction = true
        return button
    }

    func updateUIView(_ button: Button, context: Context) {
        button.onHighlight = { highlighted in
            if pressed != highlighted { pressed = highlighted }
        }
        button.onSelect = onSelect
        button.syncMenu(max: max, selection: selection)
        if button.accessibilityLabel != accessibilityLabel { button.accessibilityLabel = accessibilityLabel }
        if button.accessibilityValue != accessibilityValue { button.accessibilityValue = accessibilityValue }
        if button.accessibilityHint != accessibilityHint { button.accessibilityHint = accessibilityHint }
    }

    final class Button: UIButton {
        var onHighlight: (Bool) -> Void = { _ in }
        var onSelect: (Int) -> Void = { _ in }
        private var menuKey: (max: Int, selection: Int)?

        override var isHighlighted: Bool {
            didSet { if isHighlighted != oldValue { onHighlight(isHighlighted) } }
        }

        func syncMenu(max: Int, selection: Int) {
            guard menuKey?.max != max || menuKey?.selection != selection else { return }
            menuKey = (max, selection)
            let options = (0...max).reversed().map { count in
                UIAction(title: "\(count) of \(max)", state: count == selection ? .on : .off) { [weak self] _ in
                    self?.onSelect(count)
                }
            }
            menu = UIMenu(options: [.displayInline, .singleSelection], children: options)
        }
    }
}
#endif

private struct TodayWeekRow: View, @MainActor Equatable {
    enum Meter: Equatable { case segments, bar }

    let title: String
    let detail: String
    let value: Int
    let max: Int
    let meter: Meter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.title == rhs.title && lhs.detail == rhs.detail && lhs.value == rhs.value
            && lhs.max == rhs.max && lhs.meter == rhs.meter
    }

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
