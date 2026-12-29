import StationDesignKit
import SwiftUI

nonisolated public enum PlayheadTone: Hashable, Sendable {
    case urgent
    case current
    case upcoming
}

nonisolated public struct PlayheadCaption: Hashable, Sendable {
    public var title: String
    public var detail: String?
    public var urgent: Bool
    public var upcoming: Bool

    public init(_ title: String, detail: String? = nil, urgent: Bool = false, upcoming: Bool = false) {
        self.title = title
        self.detail = detail
        self.urgent = urgent
        self.upcoming = upcoming
    }
}

nonisolated public struct PlayheadItem: Hashable, Sendable, Identifiable {
    nonisolated public enum Kind: Hashable, Sendable {
        case bar(PlayheadTone)
        case week(PlayheadTone)
        case boost(text: String, active: Bool)
        case event(text: String, toClaim: Bool)
        case banner(name: String, art: URL?, focus: UnitPoint, rarity: PublicRarity)

        var height: CGFloat {
            switch self {
            case .bar: 10
            case .week: 14
            case .boost: 20
            case .event: 22
            case .banner: 28
            }
        }

        var label: String {
            switch self {
            case .bar, .week: ""
            case .boost(let text, _), .event(let text, _): text
            case .banner(let name, _, _, _): name
            }
        }
    }

    public var id: String
    public var start: Date
    public var end: Date
    public var kind: Kind
    public var caption: PlayheadCaption?

    public init(id: String, start: Date, end: Date, kind: Kind, caption: PlayheadCaption? = nil) {
        self.id = id
        self.start = start
        self.end = end
        self.kind = kind
        self.caption = caption
    }
}

nonisolated public struct PlayheadLane: Hashable, Sendable, Identifiable {
    public var id: String
    public var kicker: String
    public var rows: [[PlayheadItem]]

    public init(id: String, kicker: String, rows: [[PlayheadItem]]) {
        self.id = id
        self.kicker = kicker
        self.rows = rows
    }

    public static func packed(id: String, kicker: String, items: [PlayheadItem]) -> PlayheadLane {
        var rows: [[PlayheadItem]] = []
        for item in items {
            if let index = rows.firstIndex(where: { ($0.last?.end ?? .distantPast) <= item.start }) {
                rows[index].append(item)
            } else {
                rows.append([item])
            }
        }
        return PlayheadLane(id: id, kicker: kicker, rows: rows)
    }
}

nonisolated public struct PlayheadTick: Hashable, Sendable {
    public var date: Date
    public var label: String

    public init(_ date: Date, _ label: String) {
        self.date = date
        self.label = label
    }
}

nonisolated struct PlayheadLayout: Equatable {
    static let inset: CGFloat = 12
    static let firstKicker: CGFloat = 36
    static let kicker: CGFloat = 14
    static let caption: CGFloat = 16
    static let below: CGFloat = 4
    static let captionedRowGap: CGFloat = 10
    static let laneGap: CGFloat = 14
    static let bottom: CGFloat = 6
    static let clearOfNow: CGFloat = 10

    struct Placed: Equatable {
        var item: PlayheadItem
        var rect: CGRect
        var captionOrigin: CGPoint?
    }

    struct Kicker: Equatable {
        var text: String
        var y: CGFloat
    }

    let width: CGFloat
    let nowX: CGFloat
    let kickers: [Kicker]
    let items: [Placed]
    let height: CGFloat

    init(lanes: [PlayheadLane], domain: ClosedRange<Date>, now: Date, width: CGFloat) {
        self.width = width
        let span = max(1, domain.upperBound.timeIntervalSince(domain.lowerBound))
        let track = max(0, width - Self.inset * 2)
        func x(_ date: Date) -> CGFloat {
            let share = min(max(date.timeIntervalSince(domain.lowerBound) / span, 0), 1)
            return Self.inset + track * share
        }
        let nowX = x(now)
        self.nowX = nowX
        var y = Self.firstKicker
        var kickers: [Kicker] = []
        var placed: [Placed] = []
        for (laneIndex, lane) in lanes.enumerated() {
            if laneIndex > 0 { y += Self.laneGap }
            kickers.append(Kicker(text: lane.kicker, y: y))
            y += Self.kicker + Self.below
            for (rowIndex, row) in lane.rows.enumerated() {
                let captioned = row.contains { $0.caption != nil }
                if rowIndex > 0 {
                    let tallest = lane.rows[rowIndex - 1].map(\.kind.height).max() ?? 0
                    y += captioned ? Self.captionedRowGap : tallest >= 28 ? 4 : 6
                }
                let captionY = y
                if captioned { y += Self.caption + Self.below }
                for item in row {
                    let left = x(item.start), right = x(item.end)
                    let rect = CGRect(x: left + 1, y: y, width: max(item.kind.height, right - left - 2), height: item.kind.height)
                    let origin = item.caption.map { _ in CGPoint(x: max(nowX + Self.clearOfNow, rect.minX + 2), y: captionY) }
                    placed.append(Placed(item: item, rect: rect, captionOrigin: origin))
                }
                y += row.map(\.kind.height).max() ?? 0
            }
        }
        self.kickers = kickers
        self.items = placed
        height = y + Self.bottom
    }

    static func textX(in rect: CGRect, textWidth: CGFloat, nowX: CGFloat) -> CGFloat {
        let pulled = min(max(rect.minX + 9, nowX + 8), rect.maxX - textWidth - 4)
        return max(rect.minX + 4, pulled)
    }

    static func room(in rect: CGRect, nowX: CGFloat) -> CGFloat {
        rect.maxX - 9 - max(rect.minX + 9, nowX + 8)
    }

    static func fitted(_ text: String, room: CGFloat, width: (String) -> CGFloat) -> String {
        guard width(text) > room else { return text }
        let words = text.split(separator: " ").map(String.init)
        for count in stride(from: words.count - 1, through: 1, by: -1) where words[count - 1] != "·" {
            let run = words.prefix(count).joined(separator: " ")
            if width(run) <= room { return run }
        }
        return words.first ?? text
    }

    func item(at point: CGPoint) -> PlayheadItem? {
        items.last { $0.rect.insetBy(dx: 0, dy: -4).contains(point) }?.item
    }
}

public struct PlayheadStrip: View {
    private let lanes: [PlayheadLane]
    private let domain: ClosedRange<Date>
    private let now: Date
    private let ticks: [PlayheadTick]
    private let onPick: ((PlayheadItem) -> Void)?
    @State private var width: CGFloat = 370

    public init(lanes: [PlayheadLane], domain: ClosedRange<Date>, now: Date, ticks: [PlayheadTick],
                onPick: ((PlayheadItem) -> Void)? = nil) {
        self.lanes = lanes
        self.domain = domain
        self.now = now
        self.ticks = ticks
        self.onPick = onPick
    }

    public var body: some View {
        let layout = PlayheadLayout(lanes: lanes, domain: domain, now: now, width: width)
        ZStack(alignment: .topLeading) {
            PlayheadCanvas(layout: layout, ticks: ticks.map { (layout.x(of: $0.date, domain: domain), $0.label) })
                .equatable()
            ForEach(layout.items, id: \.item.id) { placed in
                if case .banner(let name, let art, let focus, let rarity) = placed.item.kind {
                    PlayheadBanner(name: name, art: art, focus: focus, rarity: rarity,
                                   nowX: layout.nowX - placed.rect.minX, size: placed.rect.size)
                        .frame(width: placed.rect.width, height: placed.rect.height)
                        .offset(x: placed.rect.minX, y: placed.rect.minY)
                }
            }
            Color(rgba: 0x0B0C0E80)
                .frame(width: layout.nowX, height: layout.height)
                .allowsHitTesting(false)
            PlayheadNow(nowX: layout.nowX, height: layout.height)
            ForEach(layout.items, id: \.item.id) { placed in
                Color.clear
                    .frame(width: placed.rect.width, height: placed.rect.height)
                    .offset(x: placed.rect.minX, y: placed.rect.minY)
                    .accessibilityElement()
                    .accessibilityLabel([placed.item.caption?.title, placed.item.kind.label, placed.item.caption?.detail]
                        .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
                    .accessibilityAddTraits(onPick == nil ? [] : .isButton)
                    .accessibilityAction { onPick?(placed.item) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: layout.height)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .contentShape(Rectangle())
        .onTapGesture { location in
            if let onPick, let item = layout.item(at: location) { onPick(item) }
        }
        .clipShape(.rect(cornerRadius: 16))
        .publicSurface(.well(radius: 16))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Timeline")
    }
}

extension PlayheadLayout {
    func x(of date: Date, domain: ClosedRange<Date>) -> CGFloat {
        let span = max(1, domain.upperBound.timeIntervalSince(domain.lowerBound))
        let share = min(max(date.timeIntervalSince(domain.lowerBound) / span, 0), 1)
        return Self.inset + max(0, width - Self.inset * 2) * share
    }
}

private struct PlayheadCanvas: View, Equatable {
    let layout: PlayheadLayout
    let ticks: [(x: CGFloat, label: String)]
    @Environment(\.stationTypography) private var typography

    nonisolated static func == (a: PlayheadCanvas, b: PlayheadCanvas) -> Bool {
        guard a.layout == b.layout, a.ticks.count == b.ticks.count else { return false }
        for idx in a.ticks.indices {
            if a.ticks[idx].x != b.ticks[idx].x || a.ticks[idx].label != b.ticks[idx].label { return false }
        }
        return true
    }

    var body: some View {
        let layout = layout, ticks = ticks, typography = typography
        Canvas { context, size in
            for tick in ticks {
                context.fill(Path(CGRect(x: tick.x.rounded(), y: 0, width: 1, height: size.height)), with: .color(Color(rgba: 0xFFFFFF0A)))
                context.draw(Text(tick.label).font(typography.font(.text(11, tabular: true))).foregroundStyle(PublicColor.muted),
                             at: CGPoint(x: tick.x + 4, y: 9), anchor: .topLeading)
            }
            for kicker in layout.kickers {
                context.draw(Text(kicker.text.uppercased()).font(typography.font(.text(10.5, .bold))).tracking(1.26)
                                .foregroundStyle(PublicColor.muted),
                             at: CGPoint(x: layout.nowX + PlayheadLayout.clearOfNow, y: kicker.y), anchor: .topLeading)
            }
            for placed in layout.items {
                if let caption = placed.item.caption, let origin = placed.captionOrigin {
                    var line = Text(caption.title).font(typography.font(.text(12, .semibold)))
                        .foregroundStyle(caption.upcoming ? PublicColor.detail : PublicColor.text)
                    if let detail = caption.detail {
                        line = Text("\(line)\(Text("  " + detail).font(typography.font(.text(12))).foregroundStyle(caption.urgent ? PublicColor.amber : PublicColor.muted))")
                    }
                    context.draw(line, at: origin, anchor: .topLeading)
                }
                Self.draw(placed, nowX: layout.nowX, typography: typography, in: &context)
            }
        }
    }

    private static func draw(_ placed: PlayheadLayout.Placed, nowX: CGFloat, typography: any StationTypography,
                             in context: inout GraphicsContext) {
        let rect = placed.rect
        switch placed.item.kind {
        case .bar(let tone), .week(let tone):
            PublicDraw.surface(&context, in: rect, shape: .rounded(5), paints: [tone.paint], shadows: tone.shadows)
        case .boost(let text, let active):
            let surface = active
                ? (PublicPaint.vertical([(0x8AF7A0FF, 0), (0x39D353FF, 0.55), (0x26A641FF, 1)]),
                   [PublicShadow.inset(0, 1, 0, 0, 0xFFFFFFAA), .outer(0, 0, 10, 0, 0x39D35366), .outer(0, 1, 2, 0, 0x00000099)])
                : (PublicPaint.vertical([(0x4A4D53D9, 0), (0x26282CD9, 1)]),
                   [PublicShadow.inset(0, 1, 0, 0, 0xFFFFFF38), .inset(0, 0, 0, 1, 0xFFFFFF14), .outer(0, 1, 2, 0, 0x00000099)])
            PublicDraw.surface(&context, in: rect, shape: .capsule, paints: [surface.0], shadows: surface.1)
            label(Text(text).font(typography.font(.text(11, .bold, expanded: true)))
                    .foregroundStyle(active ? PublicColor.onLit : PublicColor.figureDim), in: rect, nowX: nowX, context: &context)
        case .event(let text, let toClaim):
            let surface = toClaim
                ? (PublicPaint.vertical([(0x5A5E64E6, 0), (0x2E3135E6, 1)]),
                   [PublicShadow.inset(0, 1, 0, 0, 0xFFFFFF40), .inset(0, 0, 0, 1, 0xFFFFFF14), .outer(0, 1, 2, 0, 0x00000099)])
                : (PublicPaint.vertical([(0x3E4147D9, 0), (0x26282CD9, 1)]),
                   [PublicShadow.inset(0, 1, 0, 0, 0xFFFFFF26), .inset(0, 0, 0, 1, 0xFFFFFF0F), .outer(0, 1, 2, 0, 0x00000080)])
            PublicDraw.surface(&context, in: rect, shape: .capsule, paints: [surface.0], shadows: surface.1)
            let style = { (words: String) in
                Text(words).font(typography.font(.text(11, .semibold))).foregroundStyle(toClaim ? PublicColor.text : PublicColor.detail)
            }
            let words = PlayheadLayout.fitted(text, room: PlayheadLayout.room(in: rect, nowX: nowX)) {
                context.resolve(style($0)).measure(in: CGSize(width: .infinity, height: rect.height)).width
            }
            label(style(words), in: rect, nowX: nowX, context: &context)
        case .banner:
            PublicDraw.surface(&context, in: rect, shape: .rounded(7), paints: [.solid(PublicColor.artGround)],
                               shadows: [.outer(0, 1, 2, 0, 0x00000099)])
        }
    }

    private static func label(_ text: Text, in rect: CGRect, nowX: CGFloat, context: inout GraphicsContext) {
        let resolved = context.resolve(text)
        let measured = resolved.measure(in: CGSize(width: rect.width, height: rect.height))
        var clipped = context
        clipped.clip(to: PublicShape.capsule.path(in: rect))
        clipped.draw(resolved, at: CGPoint(x: PlayheadLayout.textX(in: rect, textWidth: measured.width, nowX: nowX), y: rect.midY),
                     anchor: .leading)
    }
}

private extension PlayheadTone {
    var paint: PublicPaint {
        switch self {
        case .urgent: .vertical([(0xFFD978FF, 0), (0xFFB400FF, 0.55), (0xC98A0CFF, 1)])
        case .current: .vertical([(0xFFFFFFFF, 0), (0xE6E8EBFF, 0.55), (0xBFC3C8FF, 1)])
        case .upcoming: .vertical([(0x44474DFF, 0), (0x2F3236FF, 0.55), (0x24262AFF, 1)])
        }
    }

    var shadows: [PublicShadow] {
        switch self {
        case .urgent: [.inset(0, 1, 0, 0, 0xFFFFFFAA), .outer(0, 0, 10, 0, 0xFFB40066), .outer(0, 1, 2, 0, 0x00000099)]
        case .current: [.inset(0, 1, 0, 0, 0xFFFFFFFF), .outer(0, 0, 10, 0, 0xFFFFFF2E), .outer(0, 1, 2, 0, 0x00000099)]
        case .upcoming: [.inset(0, 1, 0, 0, 0xFFFFFF26), .outer(0, 1, 2, 0, 0x00000099)]
        }
    }
}

private struct PlayheadBanner: View {
    let name: String
    let art: URL?
    let focus: UnitPoint
    let rarity: PublicRarity
    let nowX: CGFloat
    let size: CGSize

    var body: some View {
        PublicRemoteImage(art, focus: focus, knownSize: size)
            .overlay {
                LinearGradient(stops: [.init(color: Color(rgba: 0x0B0C0EB3), location: 0), .init(color: .clear, location: 0.6)],
                               startPoint: .leading, endPoint: .trailing)
            }
            .clipShape(.rect(cornerRadius: 7))
            .crtGlass(radius: 7, depth: .strip, knownSize: size)
            .overlay(alignment: .leading) {
                Text(name)
                    .fixedPublicFont(.text(12, .bold))
                    .foregroundStyle(PublicColor.white)
                    .publicGlow(Color(rgba: 0x000000CC), radius: 1.5, y: 1)
                    .lineLimit(1)
                    .padding(.leading, max(9, nowX + PlayheadLayout.clearOfNow))
            }
            .overlay(alignment: .bottom) { RarityLine(rarity, height: 2) }
            .clipShape(.rect(cornerRadius: 7))
            .allowsHitTesting(false)
    }
}

private struct PlayheadNow: View {
    let nowX: CGFloat
    let height: CGFloat

    var body: some View {
        ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(PublicColor.white)
                .frame(width: 2, height: max(0, height - 24))
                .background {
                    PublicSurface(shape: .rounded(0), paints: [.solid(.white)],
                                  shadows: [.outer(0, 0, 0, 1, 0x0B0C0E66), .outer(0, 0, 8, 0, 0xFFFFFF73)]).equatable()
                }
                .offset(x: nowX - 1, y: 24)
            Text("NOW")
                .fixedPublicFont(.text(9.5, .bold))
                .tracking(0.76)
                .foregroundStyle(PublicColor.onLit)
                .frame(width: 34, height: 18)
                .background {
                    PublicSurface(shape: .rounded(6), paints: [.vertical([(0xFFFFFFFF, 0), (0xECEEF0FF, 0.55), (0xD4D7DBFF, 1)])],
                                  shadows: [.inset(0, 1, 0, 0, 0xFFFFFFFF), .inset(0, -2, 0, 0, 0x00000024), .outer(0, 0, 0, 1, 0x0B0C0EFF),
                                            .outer(0, 0, 12, 0, 0xFFFFFF40), .outer(0, 2, 4, 0, 0x00000099)]).equatable()
                }
                .offset(x: nowX - 17, y: 6)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
