import StationCore
import StationDesignKit
import SwiftUI

/// One S-rank: the pull it arrived on, against every pull the model says one can arrive on.
struct PullsArrivalPage: View {
    let pull: PullsHistoryBoard.SRank
    let channel: SignalChannel
    let model: PityModel
    let expected: Double

    var body: some View {
        let arrival = PullsArrival(pull, model: model, expected: expected)
        PullsHistoryScreen(title: "S-rank", subtitle: channel.pullsTitle) {
            identity.padding(.bottom, 14)
            housing(arrival).padding(.bottom, 18)
            VStack(alignment: .leading, spacing: 5) {
                Text(arrival.headline).publicText(PullsHistoryStyle.headline).accessibilityAddTraits(.isHeader)
                Text(arrival.explanation).publicText(PullsStyle.body, color: PublicColor.verifyDetail)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
            .padding(.bottom, 14)
            rates(arrival).padding(.bottom, 8)
            Text(arrival.source).publicText(PullsStyle.detail).padding(.horizontal, 4)
        }
    }

    private var identity: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(pull.face.name).publicText(PullsHistoryStyle.name).accessibilityAddTraits(.isHeader)
                Text("\(pull.outcome) · \(pull.moment)").publicText(PullsHistoryStyle.status)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            PullsFace(face: pull.face, size: 68)
        }
        .padding(.leading, 4)
    }

    private func housing(_ arrival: PullsArrival) -> some View {
        PullsHistoryHousing {
            PullsReadout(title: "Arrived on pull", figure: pull.figure, lead: lead,
                         leadColor: pull.late == nil ? PullsHistoryStyle.late : PullsHistoryStyle.lead(pull.late),
                         note: "Model average\nis pull \(PullsFormat.decimal(expected))")
            VStack(alignment: .leading, spacing: 6) {
                Text("Share of S-ranks that arrive on each pull").publicText(PullsHistoryStyle.screenNote)
                PullsArrivalChart(probabilities: arrival.probabilities, pity: pull.late == nil ? nil : pull.pity,
                                  expected: expected)
                    .equatable()
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Share of S-ranks that arrive on each pull, 1 to \(model.hardPity)")
                    .accessibilityValue(pull.late == nil ? "This S-rank’s pull isn’t known exactly"
                        : "\(arrival.arrived) arrive by pull \(pull.pity)")
            }
        } totals: {
            if pull.late != nil {
                HStack(alignment: .top, spacing: 8) {
                    PullsTotal(figure: arrival.arrived, title: "arrive by pull \(pull.pity)")
                    PullsTotal(figure: arrival.longer, title: "take longer")
                }
                .padding(EdgeInsets(top: 12, leading: 8, bottom: 5, trailing: 8))
            }
        }
    }

    private var lead: String {
        guard let late = pull.late else { return "Start unknown" }
        return late == 0 ? "On average" : "\(abs(late)) \(late > 0 ? "later" : "earlier") than average"
    }

    private func rates(_ arrival: PullsArrival) -> some View {
        VStack(spacing: 0) {
            ForEach(arrival.rates) { rate in
                if rate.title != arrival.rates.first?.title { StationHairline() }
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(rate.title).publicText(PullsStyle.body, color: PublicColor.figureDim)
                    Spacer(minLength: 0)
                    Text(rate.value).publicText(PublicType.rowTitle).multilineTextAlignment(.trailing)
                }
                .frame(minHeight: PublicMetric.tap)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 16)
        .publicSurface(.well(radius: PublicRadius.tile))
    }
}

private struct PullsArrivalChart: View, Equatable {
    /// Indexed by pull; index 0 is empty.
    let probabilities: [Double]
    let pity: Int?
    let expected: Double
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    @Environment(\.stationTypography) private var typography

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.probabilities == rhs.probabilities && lhs.pity == rhs.pity && lhs.expected == rhs.expected
    }

    var body: some View {
        Canvas { context, size in
            draw(&context, in: CGRect(x: 0, y: 10, width: size.width, height: max(1, size.height - 30)))
        }
        .frame(height: 138)
    }

    private func draw(_ context: inout GraphicsContext, in rect: CGRect) {
        let hard = probabilities.count - 1
        guard hard > 0, let peak = probabilities.max(), peak > 0 else { return }
        let step = rect.width / CGFloat(hard)
        func x(_ pull: Double) -> CGFloat { rect.minX + step * (CGFloat(pull) - 0.5) }

        var reached = Path(), ahead = Path()
        for pull in 1...hard {
            let height = rect.height * probabilities[pull] / peak
            let bar = CGRect(x: x(Double(pull)) - step * 0.32, y: rect.maxY - height, width: step * 0.64, height: height)
            if pull <= pity ?? 0 { reached.addRect(bar) } else { ahead.addRect(bar) }
        }
        let ink = PublicColor.lcdInk
        context.fill(ahead, with: .color(ink.opacity(0.42)))
        context.fill(reached, with: .color(ink))
        var floor = Path()
        floor.move(to: CGPoint(x: rect.minX, y: rect.maxY + 1))
        floor.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY + 1))
        context.stroke(floor, with: .color(PublicColor.detail.opacity(0.35)), lineWidth: 0.75)

        var mean = Path()
        mean.move(to: CGPoint(x: x(expected), y: rect.minY))
        mean.addLine(to: CGPoint(x: x(expected), y: rect.maxY))
        context.stroke(mean, with: .color(PullsHistoryStyle.late.opacity(0.8)),
                       style: StrokeStyle(lineWidth: 1, dash: [3, 4]))

        if let pity, probabilities.indices.contains(pity) {
            let center = CGPoint(x: x(Double(pity)), y: rect.minY - 2)
            var stem = Path()
            stem.move(to: center)
            stem.addLine(to: CGPoint(x: center.x, y: rect.maxY - rect.height * probabilities[pity] / peak))
            context.stroke(stem, with: .color(PublicColor.text), lineWidth: 1.4)
            let halo = CGRect(x: center.x - 7, y: center.y - 7, width: 14, height: 14)
            context.fill(Path(ellipseIn: halo), with: .color(ink.opacity(0.16)))
            context.fill(Path(ellipseIn: halo.insetBy(dx: 3, dy: 3)), with: .color(PublicColor.text))
        }
        labels(&context, hard: hard, in: rect, x: x)
    }

    private func labels(_ context: inout GraphicsContext, hard: Int, in rect: CGRect, x: (Double) -> CGFloat) {
        let marked = pity.map { [$0] } ?? []
        var taken: [CGRect] = []
        for pull in marked + [1, hard] where !(pull != pity && marked.contains(pull)) {
            let style = pull == pity ? PullsHistoryStyle.axisMark : PullsHistoryStyle.axis
            let text = context.resolve(Text("\(pull)").font(typography.font(style, scale: scale)).foregroundStyle(style.color))
            let size = text.measure(in: rect.size)
            let left = min(max(rect.minX, x(Double(pull)) - size.width / 2), rect.maxX - size.width)
            let frame = CGRect(x: left, y: rect.maxY + 5, width: size.width, height: size.height)
            guard !taken.contains(where: { $0.intersects(frame.insetBy(dx: -6, dy: 0)) }) else { continue }
            taken.append(frame)
            context.draw(text, in: frame)
        }
    }
}
