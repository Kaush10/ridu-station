import StationCore
import StationDesignKit
import SwiftUI

/// Paper `1FKI-1`, `1GFP-1`.
struct PullsInstrument: View {
    let board: PullsBoard
    let expanded: Bool
    let link: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let head = board.head {
                PullsPhaseClock(head: head)
                if let ruler = head.ruler { PullsRuler(ruler: ruler) }
                if !head.pair.isEmpty {
                    HStack(spacing: 12) {
                        ForEach(head.pair, id: \.self) { featured in PullsFeaturedChip(featured: featured) }
                    }
                }
            }
            PullsNowRow(wallet: board.wallet, showsAdded: !expanded)
            if expanded { PullsIncomeTable(income: board.income, link: link) }
        }
        .padding(EdgeInsets(top: 18, leading: 16, bottom: 6, trailing: 16))
    }
}

private struct PullsPhaseClock: View {
    let head: PullsBoard.Head

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(head.phaseLabel).publicText(PullsStyle.kicker)
                clock
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                Text(head.nextLabel).publicText(PullsStyle.kicker)
                Text(head.nextDay).publicText(PullsStyle.clockSide)
            }
            .padding(.top, 22)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(head.phaseLabel.capitalized)
        .accessibilityValue("\(PullsFormat.span(head.left)) left. \(head.nextLabel.capitalized) \(head.nextDay)")
    }

    private var clock: some View {
        let parts = PullsFormat.spanParts(head.left)
        return HStack(alignment: .lastTextBaseline, spacing: 0) {
            ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                Text(part.value).publicText(PullsStyle.clockFigure).contentTransition(.numericText())
                Text(part.unit).publicText(PullsStyle.clockUnit).padding(.trailing, 6)
            }
            Text("left").publicText(PullsStyle.clockUnit)
        }
        .lineLimit(1)
        .fixedSize()
    }
}

private struct PullsRuler: View {
    let ruler: PullsBoard.Head.Ruler

    var body: some View {
        let ordered = Self.byPriority(ruler.marks)
        VStack(spacing: 8) {
            Canvas { context, size in
                let gap: CGFloat = 4, bar = CGFloat(6)
                let y = (size.height - bar) / 2
                for segment in ruler.segments {
                    let x0 = size.width * segment.lowerBound + (segment.lowerBound > 0 ? gap / 2 : 0)
                    let x1 = size.width * segment.upperBound - (segment.upperBound < 1 ? gap / 2 : 0)
                    let rect = CGRect(x: x0, y: y, width: max(0, x1 - x0), height: bar)
                    PublicDraw.surface(&context, in: rect, shape: .rounded(3), paints: [.solid(PullsStyle.well)])
                    let lit = min(rect.maxX, size.width * ruler.now) - rect.minX
                    if lit > 0 {
                        PublicDraw.surface(&context, in: CGRect(x: rect.minX, y: y, width: lit, height: bar),
                                           shape: .rounded(3), paints: [PullsMeter.paint(.text)])
                    }
                }
                let x = size.width * ruler.now
                var glow = context
                glow.addFilter(.shadow(color: .white.opacity(0.6), radius: 4))
                glow.fill(Path(roundedRect: CGRect(x: x - 1, y: (size.height - 14) / 2, width: 2, height: 14),
                               cornerRadius: 1), with: .color(.white))
            }
            .frame(height: 14)
            PullsTrackLabels(fractions: ordered.map(\.at)) {
                ForEach(ordered, id: \.self) { mark in
                    Text(mark.text)
                        .publicText(PullsStyle.rulerLabel.colored(mark.isNow ? PublicColor.text : PublicColor.muted))
                        .fontWeight(mark.isNow ? .semibold : .regular)
                        .fixedSize()
                }
            }
        }
        .padding(EdgeInsets(top: 12, leading: 14, bottom: 10, trailing: 14))
        .background(PublicColor.lcdGlass, in: .rect(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: PublicRadius.well).strokeBorder(PublicColor.black.opacity(0.6), lineWidth: 1))
        .accessibilityHidden(true)
    }

    static func byPriority(_ marks: [PullsBoard.Head.Ruler.Mark]) -> [PullsBoard.Head.Ruler.Mark] {
        let now = marks.filter(\.isNow), rest = marks.filter { !$0.isNow }
        guard let first = rest.first, rest.count > 1 else { return now + rest }
        return now + [rest[rest.count - 1]] + rest.dropFirst().dropLast() + [first]
    }
}

private struct PullsFeaturedChip: View {
    let featured: PullsBoard.Featured

    var body: some View {
        HStack(spacing: 10) {
            AgentsPortrait(name: featured.name, art: featured.art, attribute: featured.attribute, radius: 11,
                           monogram: 14)
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(featured.name).publicText(PullsStyle.chipName).lineLimit(1)
                Text(featured.detail)
                    .publicText(PullsStyle.chipDetail.colored(featured.target == nil ? PublicColor.muted
                        : PullsStyle.color(featured.tone)))
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct PullsNowRow: View {
    let wallet: PullsBoard.Wallet
    let showsAdded: Bool

    var body: some View {
        HStack(alignment: .lastTextBaseline) {
            PublicFigure("\(wallet.now)", unit: " pulls now", style: PullsStyle.pullsFigure,
                         unitStyle: PullsStyle.pullsUnit)
                .publicRoll(number: Double(wallet.now))
            Spacer(minLength: 8)
            if showsAdded && wallet.added != 0 {
                Text(PullsFormat.signed(wallet.added))
                    .publicText(PullsStyle.detail.colored(PullsStyle.green))
                    .fontWeight(.bold)
                    .padding(.trailing, 4)
            }
            PublicFigure("\(wallet.byHorizon)", unit: " by \(wallet.horizonLabel)", style: PullsStyle.pullsFigure,
                         unitStyle: PullsStyle.pullsUnit)
                .publicRoll(number: Double(wallet.byHorizon))
        }
        .accessibilityElement(children: .combine)
    }
}

/// Paper `1GNH-1`.
private struct PullsIncomeTable: View {
    let income: PullsBoard.Income
    let link: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PullsHairline().padding(.bottom, 12)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(income.title).publicText(PullsStyle.kicker)
                    PublicFigure(PullsFormat.signed(income.added), unit: income.added == 1 ? " pull" : " pulls",
                                 style: PullsStyle.incomeFigure, unitStyle: PullsStyle.incomeFigure)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(income.planLabel).publicText(PullsStyle.muted)
                    Text(income.total).publicText(PullsStyle.muted)
                }
            }
            .accessibilityElement(children: .combine)
            .padding(.bottom, 8)
            ForEach(income.lines, id: \.self) { line in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(line.title).publicText(PullsStyle.incomeTitle)
                    Text(line.rule).publicText(PullsStyle.incomeRule).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(line.amount).publicText(PullsStyle.incomeAmount)
                }
                .frame(minHeight: 32)
                .accessibilityElement(children: .combine)
            }
            if income.asksToLink {
                Button(action: link) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Link HoYoLAB to count today's claims").publicText(PullsStyle.cardTitle)
                            Text("Planning works the same without it").publicText(PullsStyle.muted)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .fixedPublicFont(.symbol(13, .semibold))
                            .foregroundStyle(PublicColor.faint)
                    }
                    .padding(14)
                    .publicSurface(.well(radius: 14))
                    .contentShape(.rect)
                }
                .buttonStyle(PullsPressStyle())
                .padding(.top, 10)
            }
        }
    }
}
