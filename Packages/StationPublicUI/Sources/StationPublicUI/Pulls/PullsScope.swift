import StationCore
import StationDesignKit
import SwiftUI

struct PullsScope: View {
    let odds: PullsBoard.Odds
    let avatar: PullsBoard.Avatar
    let editAvatar: () -> Void
    let setCashback: @MainActor @Sendable (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    PublicFigure(PullsFormat.odds(odds.now.probability),
                                 style: PublicTextStyle(56, .bold, tabular: true, maxScale: 1.2))
                    Text(odds.now.verdict.headline).publicText(PullsStyle.detail)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button(action: editAvatar) { PullsPlanAvatar(avatar: avatar, size: 76) }
                    .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
                    .accessibilityLabel("Edit plan avatar, \(avatar.title)")
            }
            PullsScopePlot(odds: odds)
            HStack(alignment: .top, spacing: 12) {
                marker(odds.now)
                if let horizon = odds.horizon {
                    Spacer(minLength: 0)
                    marker(horizon)
                }
            }
            Toggle("Cashback", isOn: Binding(get: { odds.includesCashback }, set: setCashback))
                .publicText(PullsStyle.detail)
                .tint(PullsStyle.cashback)
            PullsHairline()
            outcome
        }
        .padding(16)
        .publicSurface(.slab())
    }

    private func marker(_ marker: PullsBoard.Odds.Marker) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(marker.title).publicText(PullsStyle.kicker)
            HStack(spacing: 4) {
                Text("\(marker.budget)").publicText(PullsStyle.body)
                if marker.bonus > 0 {
                    Text("+\(marker.bonus)").publicText(PullsStyle.body.colored(PullsStyle.cashback))
                }
                Text("· \(PullsFormat.odds(marker.probability))").publicText(PullsStyle.detail)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var outcome: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 14) { outcomeStats }
                VStack(alignment: .leading, spacing: 8) { outcomeStats }
            }
            Text("Middle 50% to finish · \(odds.initialTapeRange.lowerBound)–\(odds.initialTapeRange.upperBound) initial tapes")
                .publicText(PullsStyle.muted)
            DisclosureGroup("Where you stop") {
                VStack(spacing: 7) {
                    ForEach(Array(odds.outcome.milestoneStopProbabilities.enumerated()), id: \.offset) { count, chance in
                        HStack {
                            Text("\(count) of \(odds.goals.count) goals").publicText(PullsStyle.detail)
                            Spacer()
                            Text(PullsFormat.odds(chance)).publicText(PullsStyle.detail)
                        }
                    }
                }
                .padding(.top, 8)
            }
            .publicText(PullsStyle.detail)
            .tint(PublicColor.text)
        }
    }

    @ViewBuilder private var outcomeStats: some View {
        stat("Expected spent", value: PullsFormat.decimal(odds.outcome.expectedPullsSpent))
        stat("Left on success", value: odds.outcome.expectedRemainingOnSuccess.map(PullsFormat.decimal) ?? "—")
    }

    private func stat(_ name: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).publicText(PullsStyle.statFigure)
            Text(name).publicText(PullsStyle.muted).fixedSize()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct PullsScopePlot: View {
    let odds: PullsBoard.Odds
    @State private var scrubbed: Int?

    var body: some View {
        GeometryReader { proxy in
            let inset: CGFloat = 12
            let width = max(1, proxy.size.width - inset * 2)
            let selected = min(scrubbed ?? odds.now.budget, odds.axisEnd)
            let fraction = CGFloat(selected) / CGFloat(odds.axisEnd)
            let x = inset + fraction * width
            VStack(spacing: 0) {
                PullsScopeCurves(odds: odds, inset: inset, width: width)
                    .equatable()
                    .overlay {
                        if scrubbed != nil {
                            Canvas { context, size in
                                let floor = size.height - inset
                                context.stroke(plotLine(CGPoint(x: x, y: inset), CGPoint(x: x, y: floor + 2)),
                                               with: .color(PublicColor.white), lineWidth: 1)
                                let y = floor - (floor - inset) * odds.probability(at: selected)
                                context.stroke(plotLine(CGPoint(x: x - 4, y: y), CGPoint(x: x + 4, y: y)),
                                               with: .color(PublicColor.white), lineWidth: 2)
                            }
                            .allowsHitTesting(false)
                        }
                    }
                    .contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 6).onChanged {
                        scrubbed = odds.budget(at: ($0.location.x - inset) / width)
                    })
                HStack {
                    Text("0").publicText(PullsStyle.caption)
                    Spacer()
                    Text("\(odds.axisEnd) pulls").publicText(PullsStyle.caption)
                }
                .padding(.horizontal, inset)
                .overlay {
                    if scrubbed != nil {
                        Text("\(selected) · \(PullsFormat.odds(odds.probability(at: selected)))")
                            .publicText(PullsStyle.caption.colored(PublicColor.text))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 3)
                            .background(PublicColor.black, in: .capsule)
                            .fixedSize()
                            .position(x: min(proxy.size.width - 52, max(52, x)), y: 6)
                    }
                }
                .padding(.bottom, 9)
            }
        }
        .frame(height: 154)
        .background(PublicColor.lcdGlass, in: .rect(cornerRadius: 12))
        .crtGlass(radius: 12, depth: .card)
        .accessibilityElement(children: .ignore)
        .sensoryFeedback(PublicHaptics.selection, trigger: scrubbed.map { $0 / 10 })
        .accessibilityLabel("Odds by initial pulls")
        .accessibilityValue("\(min(scrubbed ?? odds.now.budget, odds.axisEnd)) pulls, "
                            + PullsFormat.odds(odds.probability(at: scrubbed ?? odds.now.budget)))
        .accessibilityAdjustableAction { direction in
            let current = scrubbed ?? odds.now.budget
            switch direction {
            case .increment: scrubbed = min(odds.axisEnd - 1, current) + 1
            case .decrement: scrubbed = max(0, current - 1)
            @unknown default: break
            }
        }
    }
}

private struct PullsScopeCurves: View, Equatable {
    let odds: PullsBoard.Odds
    let inset: CGFloat
    let width: CGFloat

    var body: some View {
        Canvas { context, size in
            let floor = size.height - inset
            let height = floor - inset
            let nowX = inset + width * CGFloat(odds.now.budget) / CGFloat(odds.axisEnd)
            for level in 0...4 {
                let y = floor - height * CGFloat(level) / 4
                context.stroke(plotLine(CGPoint(x: inset, y: y), CGPoint(x: inset + width, y: y)),
                               with: .color(PublicColor.faint.opacity(0.35)), lineWidth: 0.5)
                let gridX = inset + width * CGFloat(level) / 4
                context.stroke(plotLine(CGPoint(x: gridX, y: inset), CGPoint(x: gridX, y: floor)),
                               with: .color(PublicColor.faint.opacity(0.35)), lineWidth: 0.5)
            }
            if let horizon = odds.horizon {
                let futureX = inset + width * CGFloat(horizon.budget) / CGFloat(odds.axisEnd)
                context.stroke(plotLine(CGPoint(x: nowX, y: floor), CGPoint(x: futureX, y: floor)),
                               with: .color(PublicColor.muted.opacity(0.6)), lineWidth: 3)
                context.stroke(plotLine(CGPoint(x: futureX, y: inset), CGPoint(x: futureX, y: floor)),
                               with: .color(PublicColor.detail), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
            }
            context.stroke(plotLine(CGPoint(x: nowX, y: inset), CGPoint(x: nowX, y: floor)),
                           with: .color(PublicColor.detail), lineWidth: 1)
            context.stroke(trace(odds.raw, floor: floor, height: height),
                           with: .color(PublicColor.detail.opacity(odds.includesCashback ? 0.55 : 1)),
                           lineWidth: 1.5)
            if odds.includesCashback {
                context.stroke(trace(odds.cashback, floor: floor, height: height),
                               with: .color(PullsStyle.cashback), lineWidth: 1.5)
            }
        }
    }

    private func trace(_ values: [Double], floor: CGFloat, height: CGFloat) -> Path {
        Path { path in
            for (index, value) in values.enumerated() {
                let point = CGPoint(x: inset + width * CGFloat(index) / CGFloat(odds.axisEnd), y: floor - height * value)
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            if let last = values.last {
                path.addLine(to: CGPoint(x: inset + width, y: floor - height * last))
            }
        }
    }
}

private func plotLine(_ from: CGPoint, _ to: CGPoint) -> Path {
    Path { path in
        path.move(to: from)
        path.addLine(to: to)
    }
}
