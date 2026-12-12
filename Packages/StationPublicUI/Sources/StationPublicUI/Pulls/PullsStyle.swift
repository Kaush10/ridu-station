import StationCore
import StationDesignKit
import SwiftUI

enum PullsStyle {
    static let ground = Color(hex: 0x141518)
    static let cashback = Color(hex: 0xC8F300)
    static let cashbackHigh = Color(hex: 0xE4FF4D)
    static let cashbackLow = Color(hex: 0x8FAE00)
    static let sectionTitle = PublicTextStyle(21, .bold, tracking: -0.01)
    static let sectionMeta = PublicTextStyle(13, tabular: true, color: PublicColor.detail)
    static let cardTitle = PublicTextStyle(15, .semibold)
    static let rowTitle = PublicTextStyle(16, .semibold)
    static let body = PublicTextStyle(15)
    static let detail = PublicTextStyle(13, tabular: true, color: PublicColor.detail)
    static let muted = PublicTextStyle(12, tabular: true, color: PublicColor.muted)
    /// "28 to go" under a dial's numeral, capped so the largest text sizes stay inside the tick ring.
    static let dialCaption = PublicTextStyle(12, tabular: true, color: PublicColor.muted, maxScale: 1.2)
    static let caption = PublicTextStyle(11, tabular: true, color: PublicColor.muted)
    static let kicker = PublicTextStyle(12, .semibold, tracking: 0.08, color: PublicColor.muted, maxScale: 1.3)
    static let number = PublicTextStyle(13, .semibold, tabular: true, color: PublicColor.faint)
    static let keyLabel = PublicTextStyle(12, .bold, color: PublicColor.text, maxScale: 1.3)
    static let keyLabelOff = PublicTextStyle(12, .bold, color: Color(hex: 0xC9CCD1), maxScale: 1.3)

    static func sheetKey(_ kind: PublicKeyKind) -> EventsKeyStyle {
        EventsKeyStyle(kind: kind, height: 52, label: EventsStyle.bigKey)
    }

    static let pullsFigure = PublicTextStyle(34, .bold, expanded: true, tracking: -0.02, tabular: true, maxScale: 1.2)
    static let incomeAmount = PublicTextStyle(15, .bold, tabular: true)
    static let percent = PublicTextStyle(22, .bold, expanded: true, tabular: true, maxScale: 1.3)
    static let percentUnit = PublicTextStyle(13, .semibold)
    static let statFigure = historyFigure(17)
    static let statUnit = historyFigure(12).colored(linkChevron)
    static let bigStat = historyFigure(22)
    static let bigStatUnit = historyFigure(14).colored(linkChevron)
    static let pityFigure = historyFigure(20)
    static let percentile = PublicTextStyle(40, .light, axes: .init(width: 132, weight: 300), tracking: -0.03,
                                            color: scopeInk, maxScale: 1.2)
    static let gaugeLabel = PublicTextStyle(9.5, tracking: 0.06, color: linkChevron, maxScale: 1.3)
    static let narrative = PublicTextStyle(15, .medium, color: scopeBody)
    static let date = PublicTextStyle(12, .semibold, tracking: 0.04, color: PublicColor.text, maxScale: 1.3)
    static let year = PublicTextStyle(11, tabular: true, color: linkChevron, maxScale: 1.3)

    private static func historyFigure(_ size: CGFloat) -> PublicTextStyle {
        PublicTextStyle(size, .semibold, axes: .init(width: 132, weight: 650), color: scopeInk, maxScale: 1.3)
    }

    static let won = Color(hex: 0x5CF27A)
    static let lost = Color(hex: 0xFF8A96)

    static func outcome(_ tone: PullHistory.SRankPull.Outcome) -> PublicTextStyle {
        let color = switch tone {
        case .won: won
        case .lost: lost
        case .guaranteed, .noFiftyFifty: scopeMarker
        }
        return PublicTextStyle(9.5, .semibold, tracking: 0.08, color: color, maxScale: 1.3)
    }

    static let scopeNumeral = StationDotMatrix.Metrics(dot: 4.8, step: 5.8, gap: 8, corner: 0.6, pointCorner: 0.8)
    static let dialNumeral = StationDotMatrix.Metrics(dot: 3.6, step: 4.4, gap: 6, corner: 0.5, pointCorner: 0.7)
    static let scopeUnit = PublicTextStyle(26, .light, axes: .init(width: 132, weight: 300), color: scopeLabel, maxScale: 1)
    static let scopeVerdict = PublicTextStyle(17, .medium, color: scopeBody, maxScale: 1.3)
    static let scopeNote = PublicTextStyle(13, tabular: true, color: scopeLabel, maxScale: 1.3)
    static let scopeName = PublicTextStyle(15, .semibold, maxScale: 1.2)
    static let scopeFigure = PublicTextStyle(15, .semibold, axes: .init(width: 112, weight: 650), tabular: true, maxScale: 1.2)
    static let scopeStat = PublicTextStyle(20, .semibold, axes: .init(width: 120, weight: 650), tabular: true, color: scopeInk, maxScale: 1.2)
    static let scopeCaption = PublicTextStyle(12, color: scopeLabel, maxScale: 1.2)
    static let scopeRow = PublicTextStyle(13, maxScale: 1.2)
    static let refundFigure = PublicTextStyle(34, .light, expanded: true, tracking: -0.03, tabular: true,
                                              color: cashback, maxScale: 1.2)
    static let refundUnit = PublicTextStyle(15, .medium, color: scopeMarker, maxScale: 1.2)
    static let refundSignal = PublicTextStyle(13, .semibold, color: scopeInk, maxScale: 1.2)
    static let menuLabel = PublicTextStyle(17, .semibold, color: menuTitle, maxScale: 1.3)
    static let dateMenu = PublicTextStyle(15, .medium, color: scopeMarker, maxScale: 1.3)
    static let tileTitle = PublicTextStyle(11.5, tracking: -0.01, color: scopeLabel, maxScale: 1.3)
    static let tileFigure = PublicTextStyle(19, .semibold, axes: .init(width: 120, weight: 650), tabular: true,
                                            color: scopeInk, maxScale: 1.3)
    static let targetFigure = PublicTextStyle(22, .semibold, axes: .init(width: 132, weight: 650), tabular: true,
                                              color: scopeInk, maxScale: 1.3)
    static let footerKey = PublicTextStyle(13, .semibold, color: scopeInk, maxScale: 1.3)
    static let footerLink = PublicTextStyle(13, .medium, color: scopeMarker, maxScale: 1.3)
    static let modeTitle = PublicTextStyle(13, .semibold, color: menuTitle, maxScale: 1.3)
    static let modeTitleOn = PublicTextStyle(13, .semibold, color: PublicColor.white, maxScale: 1.3)
    static let modeDetail = PublicTextStyle(11, color: Color(hex: 0x8A8A8A), maxScale: 1.3)
    static let modeDetailOn = PublicTextStyle(11, color: Color(hex: 0xA3A7AE), maxScale: 1.3)
    static let modeTile = Color(rgba: 0xFFFFFF0F)
    static let modeTileOn = Color(rgba: 0xFFFFFF1F)
    static let modeCheck = Color(hex: 0x0B0B0B)

    static let dialLight = Color(hex: 0x112016)
    static let dialAmber = Color(hex: 0xFFD27A)
    static let tapeWell = Color(hex: 0x15171A)
    static let encryptedReel = Color(hex: 0x9FD8FF)
    static let coinInk = Color(hex: 0x2A1A00)
    static let green = PublicColor.up
    static let amber = PublicColor.amber
    static let red = PublicColor.red
    static let silver = PublicColor.figureDim
    static let well = PublicColor.lampOff

    // The oscilloscope: its recessed well, its ink and its traces.
    static let scopeGround = Color(hex: 0x0E0F12)
    static let scopeTint = Color(hex: 0x13160F)
    static let scopeEdge = Color(hex: 0x0A0B0D)
    static let scopeTrack = Color(hex: 0x0D0E10)
    static let scopeInk = Color(hex: 0xF4F6FA)
    static let scopeBody = Color(hex: 0xE4E6EA)
    static let scopeLabel = Color(hex: 0x8A919E)
    static let scopeDim = Color(hex: 0xC9CED6)
    static let scopeLegend = Color(hex: 0xB8BDC6)
    static let scopeMarker = Color(hex: 0xD9DCE1)
    static let scopeGreen = Color(hex: 0x7FD98F)
    static let amberEdge = Color(hex: 0xC98A0C)
    static let greenEdge = Color(hex: 0x1E9E3A)
    static let redEdge = Color(hex: 0xA3221C)
    static let barLow = Color(hex: 0x2E3136)
    static let barMid = Color(hex: 0x4A4E55)
    static let barHigh = Color(hex: 0x5A5F67)
    static let menuTitle = Color(hex: 0xF2F4F7)
    static let menuChevron = Color(hex: 0xC4C7CC)
    static let dateChevron = Color(hex: 0xA3A5AA)
    static let linkChevron = Color(hex: 0x6B6E73)
    static let rule = Color(rgba: 0xFFFFFF12)

    // The plan avatar's machined bezel and its CRT screen.
    static let bezelLight = Color(hex: 0x5C6067)
    static let bezelDark = Color(hex: 0x2A2C30)
    static let bezelMid = Color(hex: 0x4E5158)
    static let bezelDeep = Color(hex: 0x222428)
    static let bezelPale = Color(hex: 0x575B62)
    static let collarTop = Color(hex: 0x1B1C1F)
    static let collarBottom = Color(hex: 0x2E3035)
    static let screenGlow = Color(hex: 0x2A2410)
    static let screenMid = Color(hex: 0x121108)
    static let screenEdge = Color(hex: 0x08090A)

    /// The darker rim of a lit bar in a verdict's colour.
    static func edge(_ tone: PullOddsTone) -> Color {
        switch tone {
        case .green: greenEdge
        case .amber: amberEdge
        case .crimson: redEdge
        }
    }

    static func color(_ tone: PullOddsTone) -> Color {
        switch tone {
        case .green: green
        case .amber: amber
        case .crimson: red
        }
    }

    static func color(_ tone: PullsBoard.Tone) -> Color {
        switch tone {
        case .green: green
        case .text: PublicColor.text
        case .amber: amber
        case .faint: PublicColor.faint
        }
    }
}

struct PullsSectionHeader<Trailing: View>: View {
    let title: String
    let trailing: Trailing

    init(_ title: String, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).publicText(PullsStyle.sectionTitle).pullsLineBox(26, maxScale: 1.6).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 4)
    }
}

extension PullsSectionHeader where Trailing == Text {
    init(_ title: String, meta: String) {
        self.init(title) { Text(meta) }
    }
}

extension PullsSectionHeader where Trailing == EmptyView {
    init(_ title: String) {
        self.init(title) { EmptyView() }
    }
}

struct PullsHairline: View {
    var body: some View {
        StationHairline()
    }
}

struct PullsMeter: View {
    let fraction: Double
    let tone: PullsBoard.Tone
    var rest: PullsBoard.Tone?
    var height: CGFloat = 6

    var body: some View {
        ZStack {
            PullsMeterTrack()
            PullsMeterFill(fraction: fraction.isFinite ? min(max(fraction, 0), 1) : 0, tone: tone, rest: rest)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    static func paint(_ tone: PullsBoard.Tone) -> PublicPaint {
        switch tone {
        case .green: .horizontal([(0x5CF27AFF, 0), (0x1FDC4AFF, 1)])
        case .amber: .horizontal([(0xFFCB4DFF, 0), (0xFFB400FF, 1)])
        case .text, .faint: .vertical([(0xF5F6F8FF, 0), (0xB9BDC4FF, 1)])
        }
    }
}

private struct PullsMeterTrack: View {
    var body: some View {
        Canvas { context, size in
            PublicDraw.surface(&context, in: CGRect(origin: .zero, size: size), shape: .rounded(size.height / 2),
                               paints: [.solid(PullsStyle.well)],
                               shadows: [.inset(0, 1, 2, 0, 0x000000BF), .outer(0, 1, 0, 0, 0xFFFFFF12)])
        }
    }
}

private struct PullsMeterFill: View, Animatable {
    var fraction: Double
    let tone: PullsBoard.Tone
    let rest: PullsBoard.Tone?

    nonisolated var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    var body: some View {
        let fraction = fraction, tone = tone, rest = rest
        Canvas { context, size in
            let width = (size.width * fraction).rounded()
            if let rest, width < size.width {
                var gap = context
                gap.opacity = 0.35
                gap.clip(to: PublicShape.rounded(size.height / 2).path(in: CGRect(origin: .zero, size: size)))
                PublicDraw.surface(&gap, in: CGRect(x: width, y: 0, width: size.width - width, height: size.height),
                                   shape: .rounded(0), paints: [PullsMeter.paint(rest)])
            }
            guard width > 0 else { return }
            let fill = CGRect(x: 0, y: 0, width: max(width, size.height), height: size.height)
            PublicDraw.surface(&context, in: fill, shape: .rounded(size.height / 2), paints: [PullsMeter.paint(tone)],
                               shadows: tone == .green ? [.outer(0, 0, 6, 0, 0x39D35359)] : [])
        }
    }
}

struct PullsDot: View {
    let color: Color
    var size: CGFloat = 6

    var body: some View {
        Circle().fill(color).frame(width: size, height: size)
            .publicCastShadow(color == PublicColor.unlit ? .clear : color.opacity(0.6), radius: 3, shape: .capsule)
            .accessibilityHidden(true)
    }
}

struct PullsTrackLabels: Layout {
    let fractions: [Double]
    var gap: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        return CGSize(width: proposal.width ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var taken: [ClosedRange<CGFloat>] = []
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            let fraction = index < fractions.count ? fractions[index] : 0
            let center: CGFloat = bounds.minX + bounds.width * CGFloat(fraction)
            let x: CGFloat = min(max(bounds.minX, center - size.width / 2), bounds.maxX - size.width)
            let span: ClosedRange<CGFloat> = (x - gap)...(x + size.width + gap)
            if taken.contains(where: { $0.overlaps(span) }) {
                subview.place(at: CGPoint(x: -10_000, y: bounds.minY), proposal: .unspecified)
                continue
            }
            taken.append(span)
            subview.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(size))
        }
    }
}

struct PullsTapeGlyph: View {
    let encrypted: Bool

    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            let body = CGRect(x: (size.width - side) / 2, y: (size.height - side * 0.72) / 2, width: side,
                              height: side * 0.72)
            let face = encrypted ? PublicPaint.vertical([(0x7FC8FFFF, 0), (0x2F7FD6FF, 1)])
                : PublicPaint.vertical([(0xE9EBEEFF, 0), (0x9A9EA5FF, 1)])
            PublicDraw.surface(&context, in: body, shape: .rounded(side * 0.14), paints: [face],
                               shadows: [.inset(0, 1, 0, 0, 0xFFFFFF66), .outer(0, 1, 2, 0, 0x00000099)])
            let window = body.insetBy(dx: side * 0.16, dy: body.height * 0.3)
            PublicDraw.surface(&context, in: window, shape: .rounded(window.height / 2),
                               paints: [.solid(PullsStyle.tapeWell)])
            for x in [window.minX + window.height / 2, window.maxX - window.height / 2] {
                let reel = CGRect(x: x - window.height * 0.32, y: window.midY - window.height * 0.32,
                                  width: window.height * 0.64, height: window.height * 0.64)
                context.fill(Path(ellipseIn: reel), with: .color(encrypted ? PullsStyle.encryptedReel : PublicColor.white))
            }
        }
        .accessibilityHidden(true)
    }
}

struct PullsBooponGlyph: View {
    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height) * 0.9
            let rect = CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side)
            PublicDraw.surface(&context, in: rect, shape: .rounded(side / 2),
                               paints: [.vertical([(0xFFD45CFF, 0), (0xF29A0CFF, 1)])],
                               shadows: [.inset(0, 1, 0, 0, 0xFFFFFF80), .outer(0, 1, 2, 0, 0x00000099)])
            let eye = side * 0.13
            for x in [rect.midX - side * 0.18, rect.midX + side * 0.18] {
                context.fill(Path(ellipseIn: CGRect(x: x - eye / 2, y: rect.midY - side * 0.1, width: eye, height: eye)),
                             with: .color(PullsStyle.coinInk))
            }
        }
        .accessibilityHidden(true)
    }
}

/// A CSS line box: the text's own line centred in `height` points, growing with Dynamic Type as far as the text does
/// (`maxScale`). SwiftUI's natural lines are shorter than the board's line heights, so rows built from bare text run
/// tight; a row of these boxes stands as tall as the board's.
private struct PullsLineBox: ViewModifier {
    let height: CGFloat
    let maxScale: CGFloat
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    func body(content: Content) -> some View {
        content.frame(minHeight: height * min(scale, maxScale))
    }
}

extension View {
    /// Sets the text in the board's line height. `maxScale` matches the text's own style; fixed-size text leaves it at 1.
    func pullsLineBox(_ height: CGFloat, maxScale: CGFloat = 1) -> some View {
        modifier(PullsLineBox(height: height, maxScale: maxScale))
    }
}
