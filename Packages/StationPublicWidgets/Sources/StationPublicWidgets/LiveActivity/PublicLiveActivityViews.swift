import StationCore
import StationDesignKit
import StationPublicUI
import SwiftUI

public struct PublicLiveActivityParts: Sendable {
    public let state: PublicLiveActivity.ContentState
    public let isStale: Bool

    public init(state: PublicLiveActivity.ContentState, isStale: Bool) {
        self.state = state
        self.isStale = isStale
    }

    var isCapped: Bool {
        guard case .battery(let battery) = state.content else { return false }
        return isStale || battery.value >= battery.max
    }

    var tone: Color {
        switch state.content {
        case .battery: isCapped ? LiveInk.red : LiveInk.amber
        case .endgame: LiveInk.amber
        case .doubleDrop: PublicColor.lampGreen
        }
    }

    var status: String {
        switch state.content {
        case .battery: isCapped ? "Capped" : "Near cap"
        case .endgame(let endgame): endgame.mode == .deadlyAssault ? "Deadly Assault" : "Shiyu Defense"
        case .doubleDrop: "Double drop"
        }
    }

    var title: String {
        let format = PublicWidgetFormat()
        switch state.content {
        case .battery(let battery): return isCapped ? "Battery is full" : "Full at \(format.time(battery.fullAt))"
        case .endgame(let endgame):
            if let stars = endgame.stars { return "\(stars) of \(endgame.maxStars) stars" }
            return endgame.rating.map { "Best \($0)" } ?? "Not cleared yet"
        case .doubleDrop(let drop): return PublicWidgetFormat.name(of: drop.kind)
        }
    }

    var symbol: String? {
        switch state.content {
        case .battery: isCapped ? "battery.100percent" : "battery.75percent"
        case .endgame: "flag.checkered"
        case .doubleDrop: nil
        }
    }

    /// The one large figure the Watch Smart Stack shows.
    var smallFigure: SmallFigure {
        switch state.content {
        case .battery(let battery):
            isCapped ? .value("\(battery.max)") : .countdown(from: battery.valueAt, to: battery.fullAt)
        case .endgame(let endgame): .countdown(from: nil, to: endgame.closes)
        case .doubleDrop(let drop): .countdown(from: nil, to: drop.ends)
        }
    }

    enum SmallFigure: Equatable {
        case value(String)
        /// A nil start counts from now.
        case countdown(from: Date?, to: Date)
    }
}

nonisolated enum LiveInk {
    static let amber = WidgetInk.rgb(0xFFB547)
    static let red = WidgetInk.rgb(0xFF453A)
    static let redFigure = WidgetInk.rgb(0xFF6A61)
    static let white = WidgetInk.rgb(0xF2F4F6)
    static let off = PublicColor.white.opacity(0x24 / 255)
    static let card = WidgetInk.rgb(0x0E0F12, 0xE6 / 255)
}

nonisolated enum LiveType {
    static let status = PublicTextStyle(13, .semibold, color: PublicColor.muted, maxScale: 1.1)
    static let title = PublicTextStyle(17, .semibold, maxScale: 1.1)
    static let figure = PublicTextStyle(28, .semibold, tabular: true, maxScale: 1)
    static let capped = PublicTextStyle(34, .semibold, tabular: true, color: LiveInk.redFigure, maxScale: 1)
    static let caption = PublicTextStyle(13, .medium, color: PublicColor.muted, maxScale: 1.1)
    static let footer = PublicTextStyle(13, .medium, tabular: true, color: PublicColor.detail, maxScale: 1.1)
    static let compact = PublicTextStyle(15, .semibold, tabular: true, maxScale: 1)
    static let star = PublicTextStyle(18, .regular, maxScale: 1)
    static let icon = PublicTextStyle(15, .semibold, maxScale: 1)
    static let iconWord = PublicTextStyle(15, .bold, maxScale: 1)
}

struct LiveIcon: View {
    let parts: PublicLiveActivityParts

    var body: some View {
        Group {
            if let symbol = parts.symbol {
                Image(systemName: symbol).publicText(LiveType.icon, color: parts.tone)
            } else {
                Text("2×").publicText(LiveType.iconWord, color: parts.tone)
            }
        }
        .frame(width: 44, height: 44)
        .publicSurface(.well(radius: 22))
        .accessibilityHidden(true)
    }
}

struct LiveHeadline: View {
    let parts: PublicLiveActivityParts

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                PublicSurface(shape: .capsule, paints: [.solid(parts.tone)]).frame(width: 8, height: 8)
                    .publicGlow(parts.tone.opacity(0.6), radius: 4)
                Text(parts.status).publicText(LiveType.status).lineLimit(1)
            }
            Text(parts.title).publicText(LiveType.title).lineLimit(1)
        }
    }
}

struct LiveFigure: View {
    let parts: PublicLiveActivityParts
    @Environment(\.publicFrozenClock) private var frozen

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            switch parts.state.content {
            case .battery(let battery):
                if parts.isCapped {
                    Text("\(battery.max)").publicText(LiveType.capped)
                    Text("of \(battery.max)").publicText(LiveType.caption)
                } else {
                    Self.ticking(WidgetClock.text(from: battery.valueAt, to: battery.fullAt, frozen: frozen))
                    Text("to cap").publicText(LiveType.caption)
                }
            case .endgame(let endgame):
                Self.countdown(to: endgame.closes, frozen: frozen)
                Text("left").publicText(LiveType.caption)
            case .doubleDrop(let drop):
                Self.countdown(to: drop.ends, frozen: frozen)
                Text("left").publicText(LiveType.caption)
            }
        }
        .lineLimit(1)
        .fixedSize()
        .frame(minWidth: 96, alignment: .trailing)
    }

    /// A ticking countdown in a fixed slot: a system timer's text asks for every point it is offered, and
    /// "18:19:00" at this size fits in 124.
    static func ticking(_ text: Text) -> some View {
        text.publicText(LiveType.figure).multilineTextAlignment(.trailing).frame(width: 124, alignment: .trailing)
    }

    @ViewBuilder static func countdown(to end: Date, frozen: Date?) -> some View {
        let now = frozen ?? Date()
        if end.timeIntervalSince(now) <= 24 * 3600 {
            ticking(WidgetClock.text(from: now, to: end, frozen: frozen))
        } else {
            Text(PublicWidgetFormat.span(end.timeIntervalSince(now))).publicText(LiveType.figure)
        }
    }
}

/// The headline and figure say in words what this draws, so VoiceOver skips it.
struct LiveBar: View {
    let parts: PublicLiveActivityParts
    nonisolated static let segments = 24
    nonisolated private static let segmentSpacing: CGFloat = 3
    @Environment(\.publicFrozenClock) private var frozen

    var body: some View {
        bar.accessibilityHidden(true)
    }

    @ViewBuilder private var bar: some View {
        switch parts.state.content {
        case .battery(let battery):
            if parts.isCapped {
                segmented { _ in LiveInk.red }
                    .publicGlow(LiveInk.red.opacity(0.5), radius: 4)
            } else if let frozen {
                let lit = battery.max > 0
                    ? Int(frozen.timeIntervalSince(battery.emptyAt) / battery.fullAt.timeIntervalSince(battery.emptyAt) * Double(Self.segments))
                    : 0
                segmented { $0 < lit ? PublicColor.lampGreen : LiveInk.off }
            } else {
                ProgressView(timerInterval: battery.emptyAt...battery.fullAt, countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .progressViewStyle(.linear)
                .tint(PublicColor.lampGreen)
                .scaleEffect(x: 1, y: 3, anchor: .center)
                .frame(height: 7)
                .clipShape(SegmentClip())
                .background { segmented { _ in LiveInk.off } }
            }
        case .endgame(let endgame):
            HStack(spacing: 0) {
                if let stars = endgame.stars {
                    ForEach(0..<(endgame.maxStars / 3), id: \.self) { group in
                        if group > 0 { Spacer(minLength: 10) }
                        HStack(spacing: 7) {
                            ForEach(0..<3, id: \.self) { index in
                                Text("★").publicText(LiveType.star,
                                                     color: group * 3 + index < stars ? PublicColor.text : LiveInk.off)
                            }
                        }
                    }
                } else {
                    Spacer(minLength: 0)
                }
            }
        case .doubleDrop(let drop):
            HStack(spacing: 3) {
                ForEach(0..<max(1, drop.days), id: \.self) { day in
                    PublicSurface(shape: .rounded(2), paints: [.solid(day < drop.elapsedDays ? LiveInk.off
                                                                      : day == drop.elapsedDays ? LiveInk.white
                                                                      : PublicColor.lampGreen)])
                        .frame(height: 7)
                }
            }
        }
    }

    private func segmented(_ color: @escaping (Int) -> Color) -> some View {
        HStack(spacing: Self.segmentSpacing) {
            ForEach(0..<Self.segments, id: \.self) { index in
                RoundedRectangle(cornerRadius: WidgetInk.graphRadius).fill(color(index)).frame(height: 7)
            }
        }
    }

    nonisolated struct SegmentClip: Shape {
        func path(in rect: CGRect) -> Path {
            let count = LiveBar.segments, spacing = LiveBar.segmentSpacing
            let width = (rect.width - CGFloat(count - 1) * spacing) / CGFloat(count)
            guard width > 0 else { return Path() }
            let segment = RoundedRectangle(cornerRadius: WidgetInk.graphRadius)
            var path = Path()
            for index in 0..<count {
                let x = rect.minX + CGFloat(index) * (width + spacing)
                path.addPath(segment.path(in: CGRect(x: x, y: rect.minY, width: width, height: rect.height)))
            }
            return path
        }
    }
}

struct LiveFooter: View {
    let parts: PublicLiveActivityParts
    @Environment(\.publicFrozenClock) private var frozen

    var body: some View {
        let format = PublicWidgetFormat()
        HStack {
            switch parts.state.content {
            case .battery(let battery):
                if parts.isCapped {
                    Text("Capped for \(WidgetClock.text(from: battery.fullAt, to: .distantFuture, countsDown: false, frozen: frozen))")
                        .publicText(LiveType.footer, color: LiveInk.redFigure)
                    Spacer()
                    Text("since \(format.time(battery.fullAt))").publicText(LiveType.footer)
                } else {
                    Text("+1 every 6 min").publicText(LiveType.footer)
                    Spacer()
                    Text("\(battery.isEstimate ? "≈" : "")\(battery.value) at \(format.time(battery.valueAt))")
                        .publicText(LiveType.footer)
                }
            case .endgame(let endgame):
                Text("Ends \(format.weekdayTime(PublicWidgetFormat.closing(endgame.closes)))").publicText(LiveType.footer)
                Spacer()
                if let other = endgame.otherCloses {
                    Text("\(endgame.mode == .deadlyAssault ? "Shiyu" : "Assault") \(PublicWidgetFormat.span(other.timeIntervalSince(frozen ?? Date()), spaced: true))")
                        .publicText(LiveType.footer)
                }
            case .doubleDrop(let drop):
                Text("2× rewards").publicText(LiveType.footer)
                Spacer()
                Text("Ends \(format.weekdayTime(PublicWidgetFormat.closing(drop.ends)))").publicText(LiveType.footer)
            }
        }
        .lineLimit(1)
    }
}

public struct PublicLiveActivityCard: View {
    let parts: PublicLiveActivityParts

    public init(parts: PublicLiveActivityParts) {
        self.parts = parts
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                LiveIcon(parts: parts)
                LiveHeadline(parts: parts)
                Spacer(minLength: 8)
                LiveFigure(parts: parts)
            }
            LiveBar(parts: parts)
            LiveFooter(parts: parts)
        }
        .padding(.vertical, 18)
        .padding(.horizontal, 20)
    }
}

public struct PublicLiveActivityCompact: View {
    nonisolated public enum Side: Sendable { case leading, trailing, minimal }

    let parts: PublicLiveActivityParts
    let side: Side
    @Environment(\.publicFrozenClock) private var frozen

    public init(parts: PublicLiveActivityParts, side: Side) {
        self.parts = parts
        self.side = side
    }

    public var body: some View {
        switch side {
        case .leading:
            Group {
                if let symbol = parts.symbol {
                    Image(systemName: symbol).publicText(LiveType.compact, color: parts.tone)
                } else {
                    Text("2×").publicText(LiveType.compact, color: parts.tone)
                }
            }
            .accessibilityLabel(parts.status)
        case .trailing:
            trailing.frame(maxWidth: 76)
        case .minimal:
            Group {
                if case .doubleDrop = parts.state.content {
                    Text("2×").publicText(PublicTextStyle(13, .bold, maxScale: 1), color: parts.tone)
                } else {
                    Circle().trim(from: 0, to: parts.isCapped ? 1 : 0.75)
                        .stroke(parts.tone, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(4)
                }
            }
            .accessibilityElement()
            .accessibilityLabel(parts.status)
        }
    }

    @ViewBuilder private var trailing: some View {
        switch parts.state.content {
        case .battery(let battery):
            if parts.isCapped {
                Text("\(battery.max)").publicText(LiveType.compact, color: parts.tone)
            } else {
                WidgetClock.text(from: battery.valueAt, to: battery.fullAt, frozen: frozen)
                    .publicText(LiveType.compact, color: parts.tone).multilineTextAlignment(.trailing)
            }
        case .endgame(let endgame):
            WidgetClock.text(from: frozen ?? Date(), to: endgame.closes, frozen: frozen)
                .publicText(LiveType.compact, color: parts.tone).multilineTextAlignment(.trailing)
        case .doubleDrop(let drop):
            let now = frozen ?? Date()
            if drop.ends.timeIntervalSince(now) <= 24 * 3600 {
                WidgetClock.text(from: now, to: drop.ends, frozen: frozen)
                    .publicText(LiveType.compact).multilineTextAlignment(.trailing)
            } else {
                Text(PublicWidgetFormat.span(drop.ends.timeIntervalSince(now))).publicText(LiveType.compact)
            }
        }
    }
}

/// The Watch Smart Stack's mirror of the Lock Screen card: status, one figure, one line, on black.
public struct PublicLiveActivitySmall: View {
    let parts: PublicLiveActivityParts
    @Environment(\.publicFrozenClock) private var frozen

    public init(parts: PublicLiveActivityParts) {
        self.parts = parts
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                PublicLiveActivityCompact(parts: parts, side: .leading).accessibilityHidden(true)
                Text(parts.status).publicText(LiveType.status)
            }
            figure
            Text(parts.title).publicText(LiveType.caption)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(PublicColor.black)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var figure: some View {
        switch parts.smallFigure {
        case .value(let value):
            Text(value).publicText(LiveType.figure, color: parts.tone)
        case .countdown(let start, let end):
            let now = start ?? frozen ?? Date()
            if end.timeIntervalSince(now) <= 24 * 3600 {
                WidgetClock.text(from: now, to: end, frozen: frozen).publicText(LiveType.figure, color: parts.tone)
            } else {
                Text(PublicWidgetFormat.span(end.timeIntervalSince(now))).publicText(LiveType.figure, color: parts.tone)
            }
        }
    }
}
