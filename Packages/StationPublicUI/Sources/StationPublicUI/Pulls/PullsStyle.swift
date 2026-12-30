import StationCore
import StationDesignKit
import SwiftUI

enum PullsStyle {
    static let cashback = Color(rgba: 0xCEFA58FF)
    static let sectionTitle = PublicTextStyle(21, .bold, tracking: -0.01)
    static let sectionMeta = PublicTextStyle(13, tabular: true, color: PublicColor.detail)
    static let cardTitle = PublicTextStyle(15, .semibold)
    static let rowTitle = PublicTextStyle(16, .semibold)
    static let body = PublicTextStyle(15)
    static let detail = PublicTextStyle(13, tabular: true, color: PublicColor.detail)
    static let muted = PublicTextStyle(12, tabular: true, color: PublicColor.muted)
    static let caption = PublicTextStyle(11, tabular: true, color: PublicColor.muted)
    static let kicker = PublicTextStyle(12, .semibold, tracking: 0.08, color: PublicColor.muted, maxScale: 1.3)
    static let number = PublicTextStyle(13, .semibold, tabular: true, color: PublicColor.faint)
    static let keyLabel = PublicTextStyle(12, .bold, color: PublicColor.text, maxScale: 1.3)
    static let keyLabelOff = PublicTextStyle(12, .bold, color: Color(hex: 0xC9CCD1), maxScale: 1.3)

    static func sheetKey(_ kind: PublicKeyKind, working: Bool = false) -> PublicKeyStyle {
        PublicKeyStyle(kind: kind, height: 52, label: EventsStyle.bigKey, phase: working ? .working : .ready)
    }

    static let dialFigure = PublicTextStyle(38, .bold, expanded: true, tabular: true, color: PublicColor.lcdInk,
                                            maxScale: 1.2)
    static let clockFigure = PublicTextStyle(52, .bold, expanded: true, tracking: -0.02, tabular: true, maxScale: 1.15)
    static let pullsFigure = PublicTextStyle(34, .bold, expanded: true, tracking: -0.02, tabular: true, maxScale: 1.2)
    static let pullsUnit = PublicTextStyle(15, color: PublicColor.muted)
    static let incomeFigure = PublicTextStyle(28, .bold, expanded: true, tabular: true, color: green, maxScale: 1.2)
    static let walletFigure = PublicTextStyle(20, .bold, expanded: true, tabular: true, maxScale: 1.3)
    static let percent = PublicTextStyle(22, .bold, expanded: true, tabular: true, maxScale: 1.3)
    static let percentUnit = PublicTextStyle(13, .semibold)
    static let statFigure = PublicTextStyle(20, .bold, expanded: true, tabular: true, maxScale: 1.3)
    static let rulerLabel = PublicTextStyle(11, tabular: true, color: PublicColor.muted, maxScale: 1.2)

    static let dialLight = Color(hex: 0x112016)
    static let dialShade = Color(hex: 0x070807)
    static let dialAmber = Color(hex: 0xFFD27A)
    static let tapeWell = Color(hex: 0x15171A)
    static let encryptedReel = Color(hex: 0x9FD8FF)
    static let coinInk = Color(hex: 0x2A1A00)
    static let green = PublicColor.up
    static let amber = PublicColor.amber
    static let well = PublicColor.lampOff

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

    static let dialNumeral = StationDotMatrix.Metrics(dot: 3.6, step: 4.4, gap: 6, corner: 0.5)
    static let dialCaption = PublicTextStyle(12, tabular: true, color: PublicColor.muted, maxScale: 1.2)
    static let cashbackHigh = Color(hex: 0xE4FF4D)
    static let cashbackLow = Color(hex: 0x8FAE00)
    static let barLow = Color(hex: 0x2E3136)
    static let barMid = Color(hex: 0x4A4E55)
    static let barHigh = Color(hex: 0x5A5F67)
    static let refundFigure = PublicTextStyle(34, .light, expanded: true, tracking: -0.03, tabular: true,
                                              color: cashback, maxScale: 1.2)
    static let scopeNumeral = StationDotMatrix.Metrics(dot: 3.6, step: 4.4, gap: 5, corner: 0.5, pointCorner: 0.7)
    static let scopeFigure = PublicTextStyle(15, .semibold, axes: .init(width: 112, weight: 650), tabular: true,
                                             color: PublicColor.lcdInk, maxScale: 1.3)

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
            Text(title).publicText(PullsStyle.sectionTitle).accessibilityAddTraits(.isHeader)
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
    /// The lit lip under the track. A canvas can't draw outside its own frame.
    private static let lip: CGFloat = 1

    var body: some View {
        Canvas { context, size in
            let height = size.height - Self.lip
            PublicDraw.surface(&context, in: CGRect(x: 0, y: 0, width: size.width, height: height),
                               shape: .rounded(height / 2), paints: [.solid(PullsStyle.well)],
                               shadows: [.inset(0, 1, 2, 0, 0x000000BF), .outer(0, Self.lip, 0, 0, 0xFFFFFF12)])
        }
        .padding(.bottom, -Self.lip)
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
