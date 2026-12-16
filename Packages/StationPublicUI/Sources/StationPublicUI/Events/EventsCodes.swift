import StationCore
import StationDesignKit
import SwiftUI

struct EventsCodeRow: View {
    let code: EventsBoard.Code
    let line: EventsCodeLine
    var expiration: String?
    var signIn: () -> Void = {}

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(line.code)
                        .publicText(EventsStyle.code, color: codeColor)
                        .fixedSize(horizontal: false, vertical: true)
                    if line.isIdle, let expiration {
                        Text("Ends \(expiration)").publicText(EventsStyle.note)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                let detail = line.isIdle && !code.rewards.isEmpty ? EventsFormat.rewards(code.rewards) : line.detail
                if !detail.isEmpty {
                    Text(detail).publicText(PublicType.detail).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            Group {
                if line.isIdle {
                    EventsCopyKey(code: line.code)
                } else if line.needsAccount {
                    // A real button, so the combined row reads and activates as one.
                    Button(action: signIn) {
                        EventsCodeMark(mark: line.mark).publicHitOutset(horizontal: 8, vertical: 14)
                    }
                    .buttonStyle(.plain)
                } else {
                    EventsCodeMark(mark: line.mark)
                }
            }
        }
        .padding(.vertical, 8)
        .frame(minHeight: 64)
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
                    EventsCheckDot(size: 20)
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
        VisibleClock(.periodic(from: .now, by: 1)) {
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
            .publicPressed(configuration.isPressed, release: PublicMotion.chromeRelease)
            .sensoryFeedback(trigger: configuration.isPressed) { _, down in down ? feel : nil }
    }
}

enum EventsRedeemBay {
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

}

struct CodeHistoryItem: Identifiable {
    let id: String
    let result: String
    let date: String

    static func history(_ codes: EventsBoard.Codes, in inputs: PublicInputs) -> [Self] {
        let format = EventsFormat(region: codes.region)
        var seen = Set<String>()
        let saved = codes.uid.map { inputs.archive.claims.redemptions(of: $0) } ?? []
        var rows = saved.reversed().compactMap { record -> Self? in
            guard seen.insert(record.code.rawValue).inserted else { return nil }
            let result = switch record.outcome {
            case .redeemed: "Redeemed"
            case .alreadyRedeemed: "Already used"
            case .expired: "Expired"
            case .invalid: "Invalid"
            case .ineligible: "Ineligible"
            }
            return Self(id: record.code.rawValue, result: result, date: format.day(record.at))
        }
        for entry in codes.expired where seen.insert(entry.code).inserted {
            rows.append(Self(id: entry.code, result: "Expired", date: entry.expires.map(format.day) ?? ""))
        }
        return rows
    }
}

struct EventsHistoryFold: View {
    let items: [CodeHistoryItem]
    @State private var open = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(PublicMotion.unlessReduced(PublicMotion.unfold, reduceMotion)) { open.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Text("History").publicText(PublicType.rowTitle)
                    Spacer(minLength: 8)
                    Text(String(items.count)).publicText(PublicType.detail)
                    StationDisclosure(expanded: open).foregroundStyle(PublicColor.muted)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(EventsRowStyle())
            .accessibilityValue(open ? "Expanded" : "Collapsed")
            if open {
                VStack(spacing: 0) {
                    ForEach(items) { item in
                        EventsHairline(color: EventsStyle.separator)
                        HStack(spacing: 10) {
                            Text(item.id).publicText(EventsStyle.codeSettled)
                            Spacer(minLength: 0)
                            VStack(alignment: .trailing, spacing: 1) {
                                Text(item.result).publicText(PublicType.detail)
                                if !item.date.isEmpty { Text(item.date).publicText(EventsStyle.note) }
                            }
                        }
                        .padding(.vertical, 9)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.horizontal, 16)
                .transition(.opacity)
            }
        }
        .publicSurface(.well(radius: 16))
    }
}

struct EventsCodesSection: View {
    let codes: EventsBoard.Codes
    var onOpen: () -> Void
    @Environment(EventsRedeemQueue.self) private var queue

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            EventsSectionHeader(title: "Redemption codes", count: nil)
            Button(action: onOpen) {
                let count = codes.waiting.count
                let available = codes.waiting.flatMap(\.rewards).map(\.polychromes).reduce(0, +)
                let active = queue.isRunning || queue.ceremony != nil
                if count > 0 && !active {
                    CodeRewardDisplay(amount: available > 0 ? available : count,
                                      caption: available > 0 ? (count == 1 ? "1 new code" : "\(count) new codes") : "Available",
                                      compact: true, countOnly: available == 0)
                } else {
                    HStack(spacing: 12) {
                        if queue.isRunning {
                            ProgressView()
                        } else {
                            Image(systemName: active ? "checklist" : "gift")
                                .foregroundStyle(PublicColor.detail)
                        }
                        Text(active ? (queue.isRunning ? "Redeeming codes…" : "Review results") : "No new codes")
                            .publicText(PublicType.rowTitle)
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(PublicColor.muted)
                    }
                    .padding(16)
                    .publicSurface(.well(radius: 16))
                }
            }
            .buttonStyle(EventsPressStyle(feel: PublicHaptics.metalKey))
            .accessibilityHint("Opens redemption codes")
            .accessibilityIdentifier("events.codes.open")
        }
        .padding(.horizontal, PublicMetric.gutter)
    }
}
