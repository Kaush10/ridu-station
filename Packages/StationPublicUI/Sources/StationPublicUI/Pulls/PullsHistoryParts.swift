import StationCore
import StationDesignKit
import SwiftUI

enum PullsHistoryStyle {
    static let title = PublicTextStyle(28, .bold, tracking: -0.03, maxScale: 1.3)
    static let name = PublicTextStyle(26, .bold, tracking: -0.03, maxScale: 1.3)
    static let headline = PublicTextStyle(19, .bold, tracking: -0.015)
    static let status = PublicTextStyle(14, tabular: true, color: PublicColor.detail)
    static let rowTitle = PublicTextStyle(16, .semibold)
    static let hero = PublicTextStyle(50, .bold, expanded: true, tracking: -0.045, tabular: true,
                                      color: PublicColor.lcdInk, maxScale: 1.1)
    static let heroUnit = PublicTextStyle(17, .medium, tabular: true, color: PublicColor.detail, maxScale: 1.1)
    static let screenTitle = PublicTextStyle(13, .semibold, color: PublicColor.figureDim, maxScale: 1.3)
    static let screenLead = PublicTextStyle(14, .semibold, maxScale: 1.3)
    static let screenNote = PublicTextStyle(13, color: PublicColor.detail, maxScale: 1.3)
    static let axis = PublicTextStyle(12, tabular: true, color: PublicColor.detail, maxScale: 1.2)
    static let axisMark = PublicTextStyle(12, .semibold, tabular: true, color: PublicColor.text, maxScale: 1.2)
    static let stat = PublicTextStyle(22, .bold, expanded: true, tracking: -0.02, tabular: true, maxScale: 1.3)
    static let statUnit = PublicTextStyle(14, tabular: true, color: PublicColor.detail, maxScale: 1.3)
    static let streak = PublicTextStyle(28, .bold, expanded: true, tracking: -0.03, tabular: true, maxScale: 1.2)
    static let logPity = PublicTextStyle(17, .semibold, expanded: true, tracking: -0.02, tabular: true, maxScale: 1.3)
    static let filter = PublicTextStyle(14, .semibold, tabular: true, maxScale: 1.2)

    static let early = PublicColor.a1Green
    static let late = PullsStyle.dialAmber

    static func lead(_ late: Int?) -> Color {
        guard let late else { return PublicColor.detail }
        return late > 0 ? Self.late : early
    }
}

/// A pushed History screen: the full width of the phone, outside the head, with the system's back button and gesture.
struct PullsHistoryScreen<Content: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) { content }
                .padding(EdgeInsets(top: 8, leading: PublicMetric.gutter, bottom: 32, trailing: PublicMetric.gutter))
        }
        .scrollIndicators(.hidden)
        .background { PublicColor.ground.ignoresSafeArea() }
        .navigationTitle(title)
        .navigationSubtitle(subtitle)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarVisibility(.visible, for: .navigationBar)
        #endif
    }
}

/// A graphite housing around a near-black screen, with figures on the metal under it.
struct PullsHistoryHousing<Screen: View, Totals: View>: View {
    @ViewBuilder let screen: Screen
    @ViewBuilder let totals: Totals

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) { screen }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .publicSurface(.instrumentWell())
            totals
        }
        .padding(9)
        .publicSurface(.slab())
    }
}

extension PullsHistoryHousing where Totals == EmptyView {
    init(@ViewBuilder screen: () -> Screen) {
        self.init(screen: screen, totals: EmptyView.init)
    }
}

struct PullsReadout: View {
    let title: String
    let figure: String
    var unit: String?
    let lead: String
    let leadColor: Color
    let note: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let stacked = typeSize.publicStacks
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).publicText(PullsHistoryStyle.screenTitle)
                PublicFigure(figure, unit: unit, style: PullsHistoryStyle.hero, unitStyle: PullsHistoryStyle.heroUnit)
            }
            if !stacked { Spacer(minLength: 0) }
            VStack(alignment: stacked ? .leading : .trailing, spacing: 4) {
                Text(lead).publicText(PullsHistoryStyle.screenLead, color: leadColor)
                Text(note).publicText(PullsHistoryStyle.screenNote)
            }
            .multilineTextAlignment(stacked ? .leading : .trailing)
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

struct PullsTotal: View {
    let figure: String
    var unit: String?
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            PublicFigure(figure, unit: unit, style: PullsHistoryStyle.stat, unitStyle: PullsHistoryStyle.statUnit)
            Text(title).publicText(PullsStyle.detail).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Agents are round, W-Engines and Bangboo keep their square icons.
struct PullsFace: View {
    let face: PullsHistoryBoard.Face
    let size: CGFloat

    var body: some View {
        AgentsPortrait(name: face.name, art: face.art, attribute: face.attribute,
                       radius: face.kind == .agent ? size / 2 : PublicRadius.lcd, monogram: size * 0.34)
            .frame(width: size, height: size)
    }
}

struct PullsChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .fixedPublicFont(.symbol(13, .semibold))
            .foregroundStyle(PublicColor.muted)
            .accessibilityHidden(true)
    }
}

/// Pity since the oldest saved pull: it climbs one per pull and drops to zero at each S-rank. A dashed climb began
/// before the saved history, or is an open streak HoYo hasn't verified.
struct PullsPityTrace: View, Equatable {
    let peaks: [PullsHistoryBoard.Peak]
    let total: Int
    let pity: Int
    let isPityExact: Bool
    let isPityVerified: Bool
    let hardPity: Int
    let average: Double
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    @Environment(\.stationTypography) private var typography

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.peaks == rhs.peaks && lhs.total == rhs.total && lhs.pity == rhs.pity && lhs.isPityExact == rhs.isPityExact
            && lhs.isPityVerified == rhs.isPityVerified && lhs.hardPity == rhs.hardPity && lhs.average == rhs.average
    }

    init(_ board: PullsHistoryBoard) {
        peaks = board.peaks
        total = board.totalPulls
        pity = board.pity
        isPityExact = board.isPityExact
        isPityVerified = board.isPityVerified
        hardPity = board.model.hardPity
        average = board.expected
    }

    private var spokenPity: String {
        if pity >= hardPity { return "unknown pity" }
        guard isPityExact else { return "at least \(pity)" }
        return isPityVerified ? "\(pity)" : "\(pity), unverified"
    }

    var body: some View {
        VStack(spacing: 6) {
            Canvas { context, size in
                draw(&context, in: CGRect(x: 4, y: 20, width: max(1, size.width - 12), height: max(1, size.height - 22)))
            }
            .frame(height: 124)
            HStack(spacing: 6) {
                Text("Oldest pull")
                Spacer(minLength: 4)
                HStack(spacing: 2) {
                    ForEach(0..<3, id: \.self) { _ in
                        Rectangle().fill(PullsHistoryStyle.late).frame(width: 4, height: 1)
                    }
                }
                Text("Average \(PullsFormat.decimal(average))").foregroundStyle(PullsHistoryStyle.late)
                Spacer(minLength: 4)
                Text("Now")
            }
            .publicText(PullsHistoryStyle.axis)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pity over \(total) pulls")
        .accessibilityValue("\(peaks.count) \(peaks.count == 1 ? "S-rank" : "S-ranks"), now at "
            + "\(spokenPity), model average \(PullsFormat.decimal(average))")
    }

    private func draw(_ context: inout GraphicsContext, in rect: CGRect) {
        func point(_ position: Int, _ pity: Int) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * CGFloat(position) / CGFloat(max(1, total)),
                    y: rect.maxY - rect.height * CGFloat(min(pity, hardPity)) / CGFloat(hardPity))
        }
        let ink = PublicColor.lcdInk
        var solid = Path(), dashed = Path(), area = Path(), marks = Path()
        func climb(from start: Int, to end: Int, pity: Int, known: Bool, drops: Bool) {
            let foot = point(start, 0), top = point(end, pity), drop = point(end, 0)
            var line = Path()
            line.move(to: foot)
            line.addLine(to: top)
            if known { solid.addPath(line) } else { dashed.addPath(line) }
            if drops {
                solid.move(to: top)
                solid.addLine(to: drop)
            }
            area.move(to: foot)
            area.addLine(to: top)
            area.addLine(to: drop)
            area.closeSubpath()
        }
        var start = 0
        for peak in peaks {
            defer { start = peak.position }
            guard !peak.hasGap else { continue }
            climb(from: start, to: peak.position, pity: peak.pity, known: peak.isFullStreak, drops: true)
            let top = point(peak.position, peak.pity)
            marks.addEllipse(in: CGRect(x: top.x - 2.5, y: top.y - 2.5, width: 5, height: 5))
        }
        if pity < hardPity { climb(from: start, to: total, pity: pity, known: isPityVerified, drops: false) }

        var floor = Path()
        floor.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        floor.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        context.stroke(floor, with: .color(PublicColor.detail.opacity(0.35)), lineWidth: 0.75)
        let mean = rect.maxY - rect.height * CGFloat(average) / CGFloat(hardPity)
        var rule = Path()
        rule.move(to: CGPoint(x: rect.minX, y: mean))
        rule.addLine(to: CGPoint(x: rect.maxX, y: mean))
        context.stroke(rule, with: .color(PullsHistoryStyle.late.opacity(0.7)),
                       style: StrokeStyle(lineWidth: 1, dash: [3, 4]))

        context.fill(area, with: .linearGradient(Gradient(colors: [ink.opacity(0.08), ink.opacity(0.01)]),
                                                 startPoint: rect.origin,
                                                 endPoint: CGPoint(x: rect.minX, y: rect.maxY)))
        context.stroke(solid, with: .color(ink.opacity(0.08)), style: StrokeStyle(lineWidth: 5, lineJoin: .round))
        context.stroke(solid, with: .color(ink), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
        context.stroke(dashed, with: .color(ink.opacity(0.8)), style: StrokeStyle(lineWidth: 1.8, dash: [4, 3]))
        if peaks.count <= 12 {
            context.fill(marks, with: .color(PublicColor.lcdGlass))
            context.stroke(marks, with: .color(ink), lineWidth: 1.2)
        }
        guard pity < hardPity else { return }
        let now = point(total, pity)
        let halo = CGRect(x: now.x - 7, y: now.y - 7, width: 14, height: 14)
        context.fill(Path(ellipseIn: halo), with: .color(ink.opacity(0.08)))
        context.fill(Path(ellipseIn: halo.insetBy(dx: 3, dy: 3)), with: .color(ink))

        label(&context, in: rect, clear: halo) { point($0.position, $0.pity) }
    }

    /// Names the two newest S-ranks where they fit.
    private func label(_ context: inout GraphicsContext, in rect: CGRect, clear: CGRect,
                       at point: (PullsHistoryBoard.Peak) -> CGPoint) {
        // Keep the entire label above the trace, including taller adjacent streaks.
        let ceiling = min(clear.minY, peaks.reduce(rect.maxY) { min($0, point($1).y) })
        var rightEdge = rect.maxX
        for peak in peaks.suffix(2).reversed() where !peak.hasGap {
            let text = context.resolve(Text(peak.label).font(typography.font(PullsHistoryStyle.axisMark, scale: scale))
                .foregroundStyle(PublicColor.text))
            let size = text.measure(in: rect.size)
            let top = point(peak)
            let x = min(max(rect.minX, top.x - size.width / 2), rightEdge - size.width)
            guard x >= rect.minX, x + size.width >= top.x, ceiling >= size.height + 4 else { continue }
            context.draw(text, in: CGRect(x: x, y: ceiling - size.height - 4, width: size.width, height: size.height))
            rightEdge = x - 8
        }
    }
}
