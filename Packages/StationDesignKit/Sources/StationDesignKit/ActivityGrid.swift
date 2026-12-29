import SwiftUI
import Synchronization

nonisolated public struct ActivityDay: Hashable, Sendable, Identifiable {
    nonisolated public enum Level: Hashable, Sendable {
        case full
        case partial
        case unobserved
    }

    public var id: String
    public var level: Level
    public var milestone: Bool
    public var isToday: Bool

    public init(id: String, level: Level, milestone: Bool = false, isToday: Bool = false) {
        self.id = id
        self.level = level
        self.milestone = milestone
        self.isToday = isToday
    }
}

/// A month of the well: its label and its week columns, each Monday to Sunday. A nil day is outside the record and
/// draws no cell (the days before the month starts, or after today).
nonisolated public struct ActivityMonth: Hashable, Sendable {
    public var name: String
    public var columns: [[ActivityDay?]]

    public init(name: String, columns: [[ActivityDay?]]) {
        self.name = name
        self.columns = columns
    }
}

nonisolated struct ActivityGridGeometry: Equatable {
    static let labelColumn: CGFloat = 18
    static let gap: CGFloat = 3
    static let header: CGFloat = 14
    static let headerGap: CGFloat = 8
    static let rowGap: CGFloat = 14

    struct Block: Equatable {
        var month: Int
        var columns: Range<Int>
        var x: CGFloat
    }

    struct Row: Equatable {
        var blocks: [Block]
        var y: CGFloat
    }

    let cell: CGFloat
    let rows: [Row]

    init(months: [ActivityMonth], style: ActivityGrid.Style, width: CGFloat) {
        cell = style.cell
        let pitch = style.cell + Self.gap
        let safeWidth = width.isFinite && width > 0 ? width : 0
        let available = max(pitch, safeWidth - Self.labelColumn)
        switch style {
        case .strip:
            let totalColumns = months.reduce(0) { $0 + $1.columns.count }
            let rawRoom = ((available + Self.gap) / pitch).rounded(.down)
            var room: Int
            if !rawRoom.isFinite || rawRoom >= CGFloat(totalColumns) {
                room = max(1, totalColumns)
            } else if rawRoom <= 1 {
                room = 1
            } else {
                room = Int(rawRoom)
            }
            var blocks: [Block] = []
            for (index, month) in months.enumerated().reversed() where room > 0 {
                let shown = min(room, month.columns.count)
                blocks.insert(Block(month: index, columns: (month.columns.count - shown)..<month.columns.count, x: 0), at: 0)
                room -= shown
            }
            var x: CGFloat = 0
            for index in blocks.indices {
                blocks[index].x = x
                x += CGFloat(blocks[index].columns.count) * pitch
            }
            rows = [Row(blocks: blocks, y: 0)]
        case .calendar:
            var rows: [Row] = []
            var blocks: [Block] = []
            var x: CGFloat = 0
            let height = Self.rowHeight(cell: style.cell)
            for (index, month) in months.enumerated() where !month.columns.isEmpty {
                let blockWidth = CGFloat(month.columns.count) * pitch - Self.gap
                if !blocks.isEmpty, x + blockWidth > available {
                    rows.append(Row(blocks: blocks, y: CGFloat(rows.count) * (height + Self.rowGap)))
                    blocks = []
                    x = 0
                }
                blocks.append(Block(month: index, columns: 0..<month.columns.count, x: x))
                x += blockWidth + 16
            }
            if !blocks.isEmpty { rows.append(Row(blocks: blocks, y: CGFloat(rows.count) * (height + Self.rowGap))) }
            self.rows = rows
        }
    }

    static func rowHeight(cell: CGFloat) -> CGFloat { header + headerGap + cell * 7 + gap * 6 }

    var height: CGFloat {
        guard let last = rows.last else { return 0 }
        return last.y + Self.rowHeight(cell: cell)
    }

    func cellRect(row: Row, block: Block, column: Int, weekday: Int) -> CGRect {
        let pitch = cell + Self.gap
        return CGRect(x: Self.labelColumn + block.x + CGFloat(column - block.columns.lowerBound) * pitch,
                      y: row.y + Self.header + Self.headerGap + CGFloat(weekday) * pitch, width: cell, height: cell)
    }

    /// A weekday's cell centre down the seven-row matrix: 0 at the matrix top, 1 at its foot.
    func depth(weekday: Int) -> Double {
        let pitch = cell + Self.gap
        return Double((CGFloat(weekday) * pitch + cell / 2) / (7 * pitch - Self.gap))
    }

    func weekdayMidY(row: Row, weekday: Int) -> CGFloat {
        row.y + Self.header + Self.headerGap + CGFloat(weekday) * (cell + Self.gap) + cell / 2
    }

    func cell(at point: CGPoint) -> (month: Int, column: Int, weekday: Int)? {
        let pitch = cell + Self.gap
        guard point.x.isFinite, point.y.isFinite, pitch.isFinite, pitch > 0 else { return nil }
        for row in rows {
            let top = row.y + Self.header + Self.headerGap
            let rawWeekday = ((point.y - top) / pitch).rounded(.down)
            guard rawWeekday.isFinite, rawWeekday >= 0, rawWeekday < 7 else { continue }
            let weekday = Int(rawWeekday)
            for block in row.blocks {
                guard point.x >= Self.labelColumn + block.x else { continue }
                let rawOffset = ((point.x - Self.labelColumn - block.x) / pitch).rounded(.down)
                guard rawOffset.isFinite, rawOffset >= 0, rawOffset < CGFloat(block.columns.count) else { continue }
                let column = block.columns.lowerBound + Int(rawOffset)
                if block.columns.contains(column) {
                    return (block.month, column, weekday)
                }
            }
        }
        return nil
    }
}

nonisolated struct ActivityGridDayAction: Sendable {
    let day: ActivityDay
    let isSelected: Bool
    let activate: @MainActor () -> Void

    var label: String {
        var parts = [dateLabel, day.level == .full ? "Full daily" : "Partial activity"]
        if day.milestone { parts.append("Milestone") }
        if day.isToday { parts.append("Today") }
        if isSelected { parts.append("Selected") }
        return parts.joined(separator: ", ")
    }

    private struct LabelCache {
        var localeIdentifier = ""
        var labels: [String: String] = [:]
    }

    private static let maxCachedLabels = 512
    private static let labelCache = Mutex(LabelCache())
    private static let gmtFormatStyle = Date.FormatStyle(date: .complete, time: .omitted, timeZone: .gmt)

    private var dateLabel: String {
        let id = day.id
        let localeID = Locale.current.identifier
        if let cached = Self.labelCache.withLock({ state -> String? in
            state.localeIdentifier == localeID ? state.labels[id] : nil
        }) {
            return cached
        }
        // A play day has no time of day. Keep parsing and narration in the same time zone.
        let date: Date
        if let fast = Self.parseISODay(id) {
            date = fast
        } else if let parsed = try? Date.ISO8601FormatStyle().year().month().day().parse(id) {
            date = parsed
        } else {
            return id
        }
        let formatted = date.formatted(Self.gmtFormatStyle)
        Self.labelCache.withLock { state in
            if state.localeIdentifier != localeID {
                state.localeIdentifier = localeID
                state.labels.removeAll(keepingCapacity: true)
            } else if state.labels.count >= Self.maxCachedLabels {
                state.labels.removeAll(keepingCapacity: true)
            }
            state.labels[id] = formatted
        }
        return formatted
    }

    /// Fast ASCII `YYYY-MM-DD` parser returning midnight UTC matching `Date.ISO8601FormatStyle().year().month().day()`.
    private static func parseISODay(_ raw: String) -> Date? {
        let utf8 = raw.utf8
        guard utf8.count == 10 else { return nil }
        var bytes: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        var i = utf8.startIndex
        func next() -> UInt8 {
            let b = utf8[i]
            i = utf8.index(after: i)
            return b
        }
        bytes.0 = next(); bytes.1 = next(); bytes.2 = next(); bytes.3 = next(); bytes.4 = next()
        bytes.5 = next(); bytes.6 = next(); bytes.7 = next(); bytes.8 = next(); bytes.9 = next()
        guard bytes.4 == 0x2D, bytes.7 == 0x2D else { return nil } // '-'
        let d0 = bytes.0 &- 0x30, d1 = bytes.1 &- 0x30, d2 = bytes.2 &- 0x30, d3 = bytes.3 &- 0x30
        let m0 = bytes.5 &- 0x30, m1 = bytes.6 &- 0x30
        let day0 = bytes.8 &- 0x30, day1 = bytes.9 &- 0x30
        guard d0 <= 9, d1 <= 9, d2 <= 9, d3 <= 9, m0 <= 9, m1 <= 9, day0 <= 9, day1 <= 9 else { return nil }
        let year = Int(d0) * 1000 + Int(d1) * 100 + Int(d2) * 10 + Int(d3)
        let month = Int(m0) * 10 + Int(m1)
        let day = Int(day0) * 10 + Int(day1)
        // Leave the Gregorian cutover and earlier dates to Foundation.
        guard year > 1582, (1...12).contains(month), day >= 1 else { return nil }
        let leap = (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
        let maxDay: Int
        switch month {
        case 1, 3, 5, 7, 8, 10, 12: maxDay = 31
        case 4, 6, 9, 11: maxDay = 30
        case 2: maxDay = leap ? 29 : 28
        default: return nil
        }
        guard day <= maxDay else { return nil }
        // Howard Hinnant civil-to-days from 1970-01-01 (proleptic Gregorian).
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = month + (month > 2 ? -3 : 9)
        let doy = (153 * mp + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        let days = era * 146_097 + doe - 719_468
        return Date(timeIntervalSince1970: Double(days) * 86_400)
    }
}

public struct ActivityGrid: View {
    nonisolated public enum Style: Hashable, Sendable {
        case strip, calendar

        var cell: CGFloat { self == .strip ? 15 : 13 }
        var radius: CGFloat { self == .strip ? 4 : 3.5 }
        var dot: CGFloat { self == .strip ? 4.6 : 4 }
    }

    private let months: [ActivityMonth]
    private let style: Style
    private let selection: String?
    private let onPick: ((ActivityDay) -> Void)?
    @State private var width: CGFloat = 0
    @State private var picks = 0

    /// `onPick` handles taps and accessibility actions on active cells. `selection` highlights the matching day.
    public init(months: [ActivityMonth], style: Style = .strip, selection: String? = nil, onPick: ((ActivityDay) -> Void)? = nil) {
        self.months = months
        self.style = style
        self.selection = selection
        self.onPick = onPick
    }

    public var body: some View {
        ActivityGridFrame(months: months, style: style) {
            ActivityGridCanvas(months: months, style: style, selection: selection)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .contentShape(Rectangle())
        .onTapGesture { location in
            guard let onPick, let day = day(at: location) else { return }
            picks += 1
            onPick(day)
        }
        .sensoryFeedback(PublicHaptics.selection, trigger: picks)
        .padding(EdgeInsets(top: 10, leading: 15, bottom: 12, trailing: 15))
        .frame(maxWidth: .infinity)
        .publicSurface(.instrumentWell())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Play activity")
        .accessibilityValue(summary)
        .accessibilityActions {
            ForEach(dayActions(width: width), id: \.day.id) { action in
                Button(action.label) {
                    picks += 1
                    action.activate()
                }
            }
        }
    }

    func dayActions(width: CGFloat) -> [ActivityGridDayAction] {
        guard let onPick else { return [] }
        let geometry = ActivityGridGeometry(months: months, style: style, width: width)
        var actions: [ActivityGridDayAction] = []
        for row in geometry.rows {
            for block in row.blocks {
                for column in block.columns {
                    for case let day? in months[block.month].columns[column].prefix(7) where day.level != .unobserved {
                        actions.append(ActivityGridDayAction(day: day, isSelected: day.id == selection) {
                            onPick(day)
                        })
                    }
                }
            }
        }
        return actions
    }

    private func day(at point: CGPoint) -> ActivityDay? {
        let geometry = ActivityGridGeometry(months: months, style: style, width: width)
        guard let hit = geometry.cell(at: point),
              let month = months[safe: hit.month],
              let column = month.columns[safe: hit.column],
              let day = column[safe: hit.weekday] ?? nil,
              day.level != .unobserved else { return nil }
        return day
    }

    private var summary: String {
        let days = months.flatMap(\.columns).flatMap { $0 }.compactMap { $0 }
        let active = days.count { $0.level != .unobserved }
        let milestones = days.count(where: \.milestone)
        return "\(active) of \(days.count) days active, \(milestones) milestones"
    }
}

private struct ActivityGridFrame: Layout {
    let months: [ActivityMonth]
    let style: ActivityGrid.Style

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil } ?? 340
        return CGSize(width: width, height: ActivityGridGeometry(months: months, style: style, width: width).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews { subview.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size)) }
    }
}

struct ActivityGridCanvas: View {
    let months: [ActivityMonth]
    let style: ActivityGrid.Style
    let selection: String?
    @Environment(\.stationTypography) private var typography

    private static let full: [(UInt32, Double)] = [(0x4BEA6CFF, 0), (0x1FDC4AFF, 0.35), (0x18B93DFF, 1)]
    private static let partial: [(UInt32, Double)] = [(0x22B847FF, 0), (0x12A338FF, 0.35), (0x0E8A2FFF, 1)]

    /// The spec runs each level's gradient once down the whole matrix, not inside each cell: a cell is one flat green,
    /// lightest on Monday and deepening toward Sunday. `depth` is the cell's centre, 0 at the matrix top, 1 at its foot.
    nonisolated static func flat(_ stops: [(UInt32, Double)], at depth: Double) -> PublicPaint {
        guard let first = stops.first, let last = stops.last else {
            return .solid(PublicColor.lampOff)
        }
        guard depth.isFinite else {
            return .solid(Color(rgba: depth == .infinity ? last.0 : first.0))
        }
        if depth <= first.1 {
            return .solid(Color(rgba: first.0))
        }
        if depth >= last.1 {
            return .solid(Color(rgba: last.0))
        }
        guard let upper = stops.firstIndex(where: { $0.1 >= depth }), upper > 0 else {
            return .solid(Color(rgba: depth <= 0 ? first.0 : last.0))
        }
        let low = stops[upper - 1], high = stops[upper]
        let span = high.1 - low.1
        guard span.isFinite, span > 0 else {
            return .solid(Color(rgba: high.0))
        }
        let fraction = (depth - low.1) / span
        guard fraction.isFinite else {
            return .solid(Color(rgba: low.0))
        }
        return .solid(Color(rgba: low.0).mix(with: Color(rgba: high.0), by: min(1, max(0, fraction)),
                                              in: .device))
    }

    var body: some View {
        let months = months, style = style, selection = selection, typography = typography
        Canvas { context, size in
            let geometry = ActivityGridGeometry(months: months, style: style, width: size.width)
            let shape = PublicShape.rounded(style.radius)
            let fullShades = (0..<7).map { Self.flat(Self.full, at: geometry.depth(weekday: $0)) }
            let partialShades = (0..<7).map { Self.flat(Self.partial, at: geometry.depth(weekday: $0)) }
            for row in geometry.rows {
                for (weekday, letter) in [(0, "M"), (2, "W"), (4, "F")] {
                    context.draw(Text(letter).font(typography.font(PublicType.weekday)).foregroundStyle(PublicType.weekday.color),
                                 at: CGPoint(x: 0, y: geometry.weekdayMidY(row: row, weekday: weekday)), anchor: .leading)
                }
                for block in row.blocks {
                    if style == .calendar || block.columns.count >= 2 {
                        context.draw(Text(months[block.month].name.uppercased()).font(typography.font(PublicType.month))
                                        .tracking(PublicType.month.size * PublicType.month.tracking).foregroundStyle(PublicType.month.color),
                                     at: CGPoint(x: ActivityGridGeometry.labelColumn + block.x, y: row.y), anchor: .topLeading)
                    }
                    for column in block.columns {
                        for (weekday, day) in months[block.month].columns[column].enumerated() {
                            guard (0..<7).contains(weekday), let day else { continue }
                            var rect = geometry.cellRect(row: row, block: block, column: column, weekday: weekday)
                            let picked = day.id == selection
                            if picked { rect = rect.insetBy(dx: -1.5, dy: -1.5) }
                            let paint: PublicPaint = switch day.level {
                            case .unobserved: .solid(PublicColor.lampOff)
                            case _ where day.isToday: .solid(PublicColor.liveGreen)
                            case .full: fullShades[weekday]
                            case .partial: partialShades[weekday]
                            }
                            PublicDraw.surface(&context, in: rect, shape: shape, paints: [paint],
                                               shadows: picked ? [.outer(0, 2, 6, 0, 0x000000B3), .outer(0, 0, 8, 0, 0xFFFFFF4D)] : [])
                            if day.milestone {
                                let dot = style.dot
                                context.fill(Path(ellipseIn: CGRect(x: rect.midX - dot / 2, y: rect.midY - dot / 2, width: dot, height: dot)),
                                             with: .color(.white))
                            }
                        }
                    }
                }
            }
        }
    }
}

public struct ActivityLegend: View {
    public init() {}

    public var body: some View {
        HStack(spacing: 14) {
            item("Full daily") { RoundedRectangle(cornerRadius: PublicRadius.activityCell).fill(PublicColor.lampGreen) }
            item("Partial") { RoundedRectangle(cornerRadius: PublicRadius.activityCell).fill(PublicColor.lampGreenDim) }
            item("Milestone") {
                RoundedRectangle(cornerRadius: PublicRadius.activityCell).fill(PublicColor.lampGreen)
                    .overlay { Circle().fill(PublicColor.white).frame(width: 3, height: 3) }
            }
            item("Unobserved") { RoundedRectangle(cornerRadius: PublicRadius.activityCell).fill(PublicColor.lampOff) }
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }

    private func item<Swatch: View>(_ title: String, @ViewBuilder swatch: () -> Swatch) -> some View {
        HStack(spacing: 6) {
            swatch().frame(width: 10, height: 10)
            Text(title).publicText(PublicType.legend).lineLimit(1)
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
