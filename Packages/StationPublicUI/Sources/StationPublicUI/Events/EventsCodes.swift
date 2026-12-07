import StationCore
import StationDesignKit
import SwiftUI

struct EventsCodeRow: View {
    enum Place {
        case card, sheet
    }

    let code: EventsBoard.Code
    let line: EventsCodeLine
    let place: Place
    var showsTrailing = true
    var signIn: () -> Void = {}

    var body: some View {
        HStack(spacing: place == .card ? 12 : 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(line.code)
                    .publicText(EventsStyle.code, color: codeColor)
                    .strikethrough(line.codeTone == .struck, color: EventsStyle.faint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if !line.detail.isEmpty {
                    HStack(spacing: 6) {
                        if place == .sheet || !showsTrailing, line.mark == .new { EventsLamp() }
                        Text(line.detail).publicText(PublicType.detail).publicLineLimit()
                    }
                }
            }
            Spacer(minLength: 8)
            if showsTrailing {
                if place == .sheet, line.isIdle {
                    EventsCopyKey(code: line.code)
                } else if line.needsAccount {
                    // A real button, so the combined row reads and activates as one.
                    Button(action: signIn) {
                        EventsCodeMark(mark: line.mark, place: place).publicHitOutset(horizontal: 8, vertical: 14)
                    }
                    .buttonStyle(.plain)
                } else {
                    EventsCodeMark(mark: line.mark, place: place)
                }
            }
        }
        .padding(.vertical, 8)
        .frame(minHeight: place == .card ? 64 : 62)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .sensoryFeedback(trigger: EventsCodeLine.phase(of: code)) { old, _ in
            old == .redeeming ? line.feel?.feedback : nil
        }
    }

    private var codeColor: Color {
        switch line.codeTone {
        case .bright: PublicColor.text
        case .settled: PublicColor.figureDim
        case .struck: EventsStyle.faint
        }
    }
}

struct EventsCodeMark: View {
    let mark: EventsCodeLine.Mark
    var place: EventsCodeRow.Place = .card

    var body: some View {
        Group {
            switch mark {
            case .new:
                HStack(spacing: 6) {
                    EventsLamp()
                    Text("New").publicText(PublicTextStyle(13, .semibold, color: PublicColor.up))
                }
            case .working:
                EventsSpinner(color: PublicColor.text)
            case .redeemed(let when):
                HStack(spacing: 6) {
                    EventsCheckDot(size: place == .sheet ? 24 : 20)
                    Text(when).publicText(PublicType.detail)
                }
            case .used:
                EventsCheckDot(size: 20, used: true)
            case .ended(let words):
                Text(words).publicText(PublicTextStyle(13, color: EventsStyle.faint))
            case .note(let words, let tone):
                Text(words).publicText(PublicTextStyle(13, .semibold, color: color(tone)))
            case .wait(let until):
                EventsWaitFigure(until: until)
            }
        }
        .transition(.opacity)
        .animation(PublicMotion.light, value: mark)
    }

    private func color(_ tone: EventsCodeLine.Tone) -> Color {
        switch tone {
        case .muted: PublicColor.muted
        case .amber: PublicColor.amber
        case .red: PublicColor.down
        }
    }
}

struct EventsWaitFigure: View {
    let until: Date
    var color = PublicColor.amber
    var style = PublicTextStyle(13, .semibold, tabular: true)
    @Environment(PublicStation.self) private var station

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            Text(EventsFormat.seconds(until.timeIntervalSince(station.now())))
                .publicText(style, color: color)
                .publicRoll(Int(until.timeIntervalSince(station.now())), countsDown: true)
        }
    }
}

struct EventsCopyKey: View {
    let code: String
    @State private var copied = false

    var body: some View {
        Button {
            EventsPasteboard.copy(code)
            copied = true
        } label: {
            EventsCopyGlyph(copied: copied, color: PublicColor.figureDim)
                .frame(width: PublicMetric.keyCompact, height: PublicMetric.keyCompact)
                .publicSurface(.metalKey())
                .frame(width: PublicMetric.tap, height: PublicMetric.tap)
                .contentShape(Circle())
        }
        .buttonStyle(EventsPressStyle())
        .frame(width: PublicMetric.keyCompact)
        .accessibilityLabel("Copy \(code)")
        .accessibilityValue(copied ? "Copied" : "")
        .sensoryFeedback(PublicHaptics.glassKey, trigger: copied) { _, now in now }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(1.5))
            copied = false
        }
    }
}

struct EventsCopyGlyph: View {
    let copied: Bool
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            EventsGlyph.copy
                .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                .frame(width: 16, height: 16)
                .modifier(Swap(shown: !copied, reduce: reduceMotion))
            EventsGlyph.historyCheck
                .stroke(copied ? PublicColor.up : color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .frame(width: 16, height: 16)
                .modifier(Swap(shown: copied, reduce: reduceMotion))
        }
        .animation(PublicMotion.light, value: copied)
    }

    private struct Swap: ViewModifier {
        let shown: Bool
        let reduce: Bool

        func body(content: Content) -> some View {
            content
                .opacity(shown ? 1 : 0)
                .scaleEffect(shown || reduce ? 1 : 0.8)
                .blur(radius: shown || reduce ? 0 : 4)
        }
    }
}

struct EventsPressStyle: ButtonStyle {
    var feel: SensoryFeedback?

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .publicPressed(configuration.isPressed)
            .sensoryFeedback(trigger: configuration.isPressed) { _, down in down ? feel : nil }
    }
}

struct EventsRedeemBay: View {
    nonisolated struct GuestCopy: Equatable {
        let title: String
        let payload: String
    }

    nonisolated static func guestCopy(for codes: EventsBoard.Codes) -> GuestCopy? {
        guard !codes.canRedeem, !codes.new.isEmpty else { return nil }
        if let only = codes.new.first, codes.new.count == 1 {
            return GuestCopy(title: "Copy code", payload: only.code)
        }
        return GuestCopy(title: "Copy all \(codes.new.count) codes",
                         payload: codes.new.map(\.code).joined(separator: "\n"))
    }

    let codes: EventsBoard.Codes
    let place: EventsCodeRow.Place
    var onLink: () -> Void
    @Environment(PublicStation.self) private var station
    @Environment(EventsRedeemQueue.self) private var queue
    @State private var copied = false

    private enum Face: Hashable {
        case redeem(Int), held, wait(Date), sent, none
    }

    private var face: Face {
        let phases = codes.new.compactMap(EventsCodeLine.phase(of:))
        if queue.isRunning || phases.contains(.redeeming) { return .held }
        let sendable = codes.sendable
        if !sendable.isEmpty { return .redeem(sendable.count) }
        for case .rateLimited(let until) in phases { return .wait(until) }
        return phases.contains(.redeemed) ? .sent : .none
    }

    private var height: CGFloat { place == .sheet ? 50 : PublicMetric.key }

    var body: some View {
        VStack(spacing: 8) {
            if codes.canRedeem {
                let face = face
                ZStack { key(face) }
                    .animation(PublicMotion.light, value: face)
                if face != .sent, let uid = codes.uid {
                    Text(EventsFormat.uidLine(uid, region: codes.region))
                        .publicText(EventsStyle.note)
                        .frame(maxWidth: .infinity)
                }
            } else {
                if let guestCopy = Self.guestCopy(for: codes) {
                    Button {
                        EventsPasteboard.copy(guestCopy.payload)
                        copied = true
                    } label: {
                        HStack(spacing: 8) {
                            EventsCopyGlyph(copied: copied, color: PublicColor.onLit)
                            Text(copied ? "Copied" : guestCopy.title).contentTransition(.opacity)
                        }
                    }
                    .buttonStyle(EventsKeyStyle(height: height, label: label))
                    .sensoryFeedback(PublicHaptics.glassKey, trigger: copied) { _, now in now }
                    .task(id: copied) {
                        guard copied else { return }
                        try? await Task.sleep(for: .seconds(1.5))
                        copied = false
                    }
                }
                Button(action: onLink) {
                    HStack(spacing: 10) {
                        EventsGlyph.link
                            .stroke(PublicColor.figureDim, style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
                            .frame(width: 18, height: 18)
                        Text("Link HoYoLAB to redeem in one tap")
                            .publicText(PublicType.rowTitle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        EventsGlyph.chevron
                            .stroke(PublicColor.muted, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                            .frame(width: 8, height: 12)
                    }
                    .padding(.leading, 12)
                    .padding(.trailing, 14)
                    .padding(.vertical, 6)
                    .frame(minHeight: 48)
                    .publicSurface(EventsStyle.linkRow)
                    .contentShape(.rect(cornerRadius: 14))
                }
                .buttonStyle(EventsPressStyle(feel: PublicHaptics.metalKey))
            }
        }
    }

    private var label: PublicTextStyle { place == .sheet ? EventsStyle.sheetKey : PublicType.keyLabel }

    @ViewBuilder private func key(_ face: Face) -> some View {
        switch face {
        case .redeem(let count):
            Button {
                Task { await queue.redeem(codes.sendable, with: station) }
            } label: {
                HStack(spacing: 8) {
                    EventsGlyph.key
                        .stroke(PublicColor.onLit, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                        .frame(width: 18, height: 18)
                    Text(count == 1 ? "Redeem on HoYoLAB" : "Redeem \(count) on HoYoLAB").contentTransition(.numericText())
                }
            }
            .buttonStyle(EventsKeyStyle(height: height, label: label))
            .transition(.opacity)
        case .held:
            HStack(spacing: 8) {
                EventsSpinner()
                Text("Redeeming…").publicText(label, color: PublicColor.onLit.opacity(0.7))
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .publicSurface(EventsStyle.heldKey)
            .accessibilityElement(children: .combine)
            .transition(.opacity)
        case .wait(let until):
            HStack(spacing: 8) {
                Text("Try again in").publicText(label, color: PublicColor.onLit.opacity(0.7))
                EventsWaitFigure(until: until, color: PublicColor.onLit.opacity(0.7), style: label.colored(PublicColor.onLit))
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .publicSurface(EventsStyle.heldKey)
            .accessibilityElement(children: .combine)
            .transition(.opacity)
        case .sent:
            HStack(spacing: 8) {
                EventsLamp()
                Text("Sent to in-game mail").publicText(PublicTextStyle(15, .semibold, color: PublicColor.up))
            }
            .frame(maxWidth: .infinity)
            .frame(height: PublicMetric.key)
            .transition(.opacity)
        case .none:
            EmptyView()
        }
    }
}

struct EventsHistoryRow: View {
    let line: EventsCodeLine

    var body: some View {
        HStack(spacing: 10) {
            if line.codeTone == .struck {
                Text(line.code)
                    .publicText(EventsStyle.codeSettled, color: EventsStyle.faint)
                    .strikethrough(color: EventsStyle.faint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 8)
                EventsCodeMark(mark: line.mark)
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    Text(line.code).publicText(EventsStyle.codeSettled).lineLimit(1).minimumScaleFactor(0.7)
                    Text(line.detail).publicText(PublicTextStyle(13, color: PublicColor.muted)).publicLineLimit()
                }
                Spacer(minLength: 8)
                EventsCodeMark(mark: line.mark)
            }
        }
        .padding(.vertical, 6)
        .frame(minHeight: line.codeTone == .struck ? 46 : 56)
        .accessibilityElement(children: .combine)
    }
}

struct EventsHistoryFold: View {
    let codes: EventsBoard.Codes
    let now: Date
    let format: EventsFormat
    let alone: Bool
    @State private var open = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(PublicMotion.unlessReduced(PublicMotion.unfold, reduceMotion)) { open.toggle() }
            } label: {
                HStack(spacing: 8) {
                    EventsGlyph.historyCheck
                        .stroke(codes.redeemed.isEmpty ? EventsStyle.faint : PublicColor.up,
                                style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .frame(width: 14, height: 14)
                    Text(codes.historyLine)
                        .publicText(alone ? PublicTextStyle(15, color: PublicColor.detail) : PublicTextStyle(13, color: PublicColor.muted))
                        .contentTransition(.numericText())
                    Spacer(minLength: 8)
                    EventsCaret(open: open)
                }
                .padding(.leading, 16)
                .padding(.trailing, 22)
                .padding(.vertical, 8)
                .frame(minHeight: alone ? 52 : 46)
                .contentShape(Rectangle())
            }
            .buttonStyle(EventsRowStyle())
            .accessibilityLabel(codes.historyLine)
            .accessibilityValue(open ? "Expanded" : "Collapsed")
            if open {
                VStack(spacing: 0) {
                    ForEach(Array((codes.redeemed + codes.expired).enumerated()), id: \.element.id) { index, code in
                        if index > 0 { EventsHairline(color: EventsStyle.hairline) }
                        EventsHistoryRow(line: EventsCodeLine(code, now: now, format: format))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 6)
                .transition(.opacity)
            }
        }
        .publicSurface(EventsStyle.fold)
    }
}

struct EventsCaret: View {
    let open: Bool

    var body: some View {
        EventsGlyph.caret
            .stroke(PublicColor.muted, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
            .frame(width: 12, height: 8)
            .rotationEffect(.degrees(open ? 180 : 0))
            .accessibilityHidden(true)
    }
}

struct EventsCodesSection: View {
    let codes: EventsBoard.Codes
    let now: Date
    let format: EventsFormat
    var onOpen: () -> Void
    var onLink: () -> Void
    @Environment(EventsRedeemQueue.self) private var queue
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let waiting = codes.waiting
        VStack(alignment: .leading, spacing: 12) {
            EventsSectionHeader(title: "Redemption codes",
                                count: waiting.isEmpty ? "No new codes" : "\(waiting.count) new")
            PublicSlab(padding: EdgeInsets()) {
                VStack(spacing: 0) {
                    if !waiting.isEmpty {
                        sealedBundle(waiting)
                        if !codes.canRedeem {
                            EventsHairline(color: EventsStyle.separator)
                            EventsRedeemBay(codes: codes, place: .card, onLink: onLink)
                                .padding(EdgeInsets(top: 12, leading: 14, bottom: 14, trailing: 14))
                        }
                    } else if !codes.redeemed.isEmpty || !codes.expired.isEmpty {
                        EventsHistoryFold(codes: codes, now: now, format: format, alone: true)
                    } else {
                        Text("No codes right now")
                            .publicText(PublicTextStyle(15, color: PublicColor.detail))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .frame(minHeight: 52)
                    }
                }
                .clipShape(.rect(cornerRadius: PublicRadius.slab, style: .continuous))
            }
        }
        .padding(.horizontal, PublicMetric.gutter)
    }

    private func sealedBundle(_ waiting: [EventsBoard.Code]) -> some View {
        let polychromes = waiting.flatMap(\.rewards).map(\.polychromes).reduce(0, +)
        return HStack(spacing: 16) {
            Button(action: onOpen) {
                EventsMiniEnvelopeView(codes: waiting.map(\.code))
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 0) {
                Text("\(waiting.count) \(waiting.count == 1 ? "code" : "codes")")
                    .publicText(PublicType.detail)
                    .padding(.bottom, 2)
                if polychromes > 0 {
                    let layout = typeSize.publicStacks
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                        : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 6))
                    layout {
                        Text(EventsFormat.number(polychromes))
                            .publicText(EventsStyle.bundleFigure)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Text("Polychromes")
                            .publicText(EventsStyle.bundleUnit)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .padding(.bottom, 14)
                } else {
                    Text("In-game Mail")
                        .publicText(PublicType.rowTitle)
                        .padding(.bottom, 14)
                }
                Button(codes.canRedeem ? "Open" : "View", action: onOpen)
                    .buttonStyle(EventsKeyStyle(kind: .lit, height: 40, label: PublicType.keyLabel))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16))
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens redemption codes")
    }
}
