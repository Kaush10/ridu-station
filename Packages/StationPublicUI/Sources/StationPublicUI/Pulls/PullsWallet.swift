import StationCore
import StationDesignKit
import SwiftUI

/// What the wallet holds in pulls, what cashback adds, and what farming to the horizon brings.
struct PullsResourcesCard: View {
    let wallet: PullsBoard.Wallet
    let farming: PullsForecast.Budget
    let now: PullsBoard.Odds.Marker?
    let horizon: PullsBoard.Odds.Marker?
    let planID: SavedPullPlan.ID?
    let editWallet: () -> Void
    let forecast: () -> Void
    @Environment(PublicStation.self) private var station

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button(action: editWallet) {
                HStack(spacing: 6) {
                    PullsResourceTile(title: "Polychrome", value: wallet.polychromes,
                                      note: "= \(PullsFormat.number(wallet.polychromePulls)) pulls") { PolychromeGlyph() }
                    PullsResourceTile(title: "Tapes", value: wallet.encrypted,
                                      note: "= \(PullsFormat.number(wallet.encrypted)) pulls") { PullsTapeGlyph(encrypted: true) }
                    PullsResourceTile(title: "Signal", value: wallet.signal,
                                      note: "\(PullWallet.residualSignalPerPull) = 1 tape") { PullsSignalGlyph() }
                }
                .contentShape(.rect)
            }
            .buttonStyle(PullsPressStyle())
            .accessibilityHint("Edits your wallet")
            sums
            HStack(spacing: 10) {
                StationSegments(title: "Income", options: [.init(value: nil, title: "Now")]
                                    + PatchIncomeCalculator.Plan.allCases.map { .init(value: $0, title: $0.pullsKey) },
                                selection: income)
                dateMenu
            }
            Button(action: forecast) {
                HStack(spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        PullsTabular(PullsFormat.signed(wallet.added) + " farmed", size: 13, weight: .bold,
                                  color: PullsStyle.scopeInk)
                        Text("· By \(wallet.horizonLabel)").publicText(PullsStyle.scopeNote).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        PullsTabular("→ ", size: 12)
                        PullsTabular(PullsFormat.number(wallet.byHorizon), size: 12, weight: .bold, color: PullsStyle.scopeInk)
                        if let horizon {
                            PullsTabular(" · ", size: 12)
                            PullsTabular(PullsFormat.odds(horizon.probability), size: 12, weight: .bold,
                                      color: PullsStyle.color(horizon.verdict.tone))
                        }
                    }
                    Image(systemName: "chevron.right")
                        .fixedPublicFont(.symbol(11, .semibold))
                        .foregroundStyle(PullsStyle.linkChevron)
                        .accessibilityHidden(true)
                }
                .padding(.vertical, 10)
                .padding(.horizontal, 12)
                .frame(minHeight: 36)
                .publicSurface(.glassWell(shape: .rounded(12)))
                .contentShape(.rect)
            }
            .buttonStyle(PullsPressStyle())
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Farming Forecast Breakdown")
            .accessibilityValue("\(PullsFormat.signed(wallet.added)) farmed by \(wallet.horizonLabel), \(wallet.byHorizon) pulls")
        }
        .padding(14)
        .publicSurface(.slab())
    }

    private var sums: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                PullsTabular("\(wallet.polychromePulls) + \(wallet.encrypted) + \(wallet.signalTapes) = ", size: 12)
                PullsTabular(PullsFormat.number(wallet.onHand), size: 15, weight: .bold, color: PullsStyle.scopeInk)
                PullsTabular(" on hand", size: 12)
            }
            Spacer(minLength: 0)
            if let now, now.bonus > 0 {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    PullsTabular(PullsFormat.signed(now.bonus) + " cashback ≈ ", size: 12)
                    PullsTabular(PullsFormat.number(wallet.onHand + now.bonus), size: 15, weight: .bold)
                }
            }
        }
        .padding(.horizontal, 2)
        .accessibilityElement(children: .combine)
    }

    private var dateMenu: some View {
        Menu {
            Button("Today") { setHorizon(farming.today) }
            if let phaseTwo = farming.phaseTwo { Button("Phase 2") { setHorizon(phaseTwo) } }
            if let patchEnd = farming.patchEnd { Button("Patch End") { setHorizon(patchEnd) } }
            Button("Custom…", action: forecast)
        } label: {
            HStack(spacing: 6) {
                Text(wallet.horizonLabel).publicText(PullsStyle.dateMenu).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .fixedPublicFont(.symbol(11, .semibold))
                    .foregroundStyle(PullsStyle.dateChevron)
                    .accessibilityHidden(true)
            }
            .padding(.trailing, 2)
            .frame(minHeight: 32)
            .contentShape(.rect.inset(by: -6))
        }
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Forecast date, \(wallet.horizonLabel)")
    }

    private var income: Binding<PatchIncomeCalculator.Plan?> {
        Binding(get: { wallet.selectedIncome }, set: { plan in
            guard let plan else { return setHorizon(farming.today) }
            Task {
                await station.setIncome(plan)
                if wallet.horizon == farming.today {
                    let day = farming.patchEnd ?? farming.phaseTwo
                        ?? farming.today.adding(days: PatchIncomeCalculator.Rates().patchDays)
                    await station.setForecastHorizon(day, planID: planID)
                }
            }
        })
    }

    private func setHorizon(_ day: GameDay) {
        Task { await station.setForecastHorizon(day, planID: planID) }
    }
}

private struct PullsResourceTile<Glyph: View>: View {
    let title: String
    let value: Int
    let note: String
    @ViewBuilder let glyph: Glyph
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            let heading = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
                : AnyLayout(HStackLayout(spacing: 5))
            heading {
                glyph.frame(width: 18, height: 18)
                Text(title).publicText(PullsStyle.tileTitle).publicLineLimit()
            }
            PublicFigure(PullsFormat.number(value), style: PullsStyle.tileFigure)
            PullsTabular(note, size: 10.5, color: PullsStyle.scopeLegend)
        }
        .padding(.top, 10)
        .padding(.horizontal, 10)
        .padding(.bottom, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(.glassWell(shape: .rounded(14)))
        .accessibilityElement(children: .combine)
    }
}

/// The residual Signal mark: a lime-rimmed chip holding one green pulse.
private struct PullsSignalGlyph: View {
    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 18
            let origin = CGPoint(x: size.width / 2 - 7 * scale, y: size.height / 2 - 5 * scale)
            let points: [CGPoint] = [(1, 5), (3.2, 5), (4.6, 1.5), (7, 8.5), (9, 3.5), (10.2, 5), (13, 5)]
                .map { CGPoint(x: origin.x + $0.0 * scale, y: origin.y + $0.1 * scale) }
            var pulse = Path()
            pulse.addLines(points)
            context.stroke(pulse, with: .color(PullsStyle.green),
                           style: StrokeStyle(lineWidth: 1.4 * scale, lineCap: .round, lineJoin: .round))
        }
        .background {
            PublicSurface(shape: .rounded(6), paints: [.solid(PullsStyle.scopeGround)],
                          shadows: [.inset(0, 0, 0, 1, 0xC8F30040)])
        }
        .accessibilityHidden(true)
    }
}
