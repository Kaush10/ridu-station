import StationCore
import StationDesignKit
import SwiftUI

/// Paper `1DAO-1`.
struct PullsWalletCard: View {
    let wallet: PullsBoard.Wallet
    let editWallet: () -> Void
    let setPlan: (PatchIncomeCalculator.Plan) -> Void
    @Binding var horizon: GameDay?
    let commitHorizon: (GameDay) -> Void
    @State private var planTouches = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Button(action: editWallet) {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 14) {
                    GridRow {
                        PullsCurrency(value: wallet.polychromes, title: "Polychromes") { PolychromeGlyph() }
                        PullsCurrency(value: wallet.encrypted, title: "Encrypted") { PullsTapeGlyph(encrypted: true) }
                    }
                    GridRow {
                        PullsCurrency(value: wallet.master, title: "Master") { PullsTapeGlyph(encrypted: false) }
                        PullsCurrency(value: wallet.boopons, title: "Boopons") { PullsBooponGlyph() }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(PullsPressStyle())
            .accessibilityHint("Edits your wallet")
            PullsHairline()
            HStack(alignment: .lastTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Limited pulls now").publicText(PullsStyle.muted)
                    PublicFigure("\(wallet.now)", style: PullsStyle.pullsFigure).publicRoll(number: Double(wallet.now))
                }
                Spacer(minLength: 8)
                Image(systemName: "arrow.right")
                    .fixedPublicFont(.symbol(17, .medium))
                    .foregroundStyle(PublicColor.faint)
                    .accessibilityHidden(true)
                    .padding(.bottom, 8)
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("By \(wallet.horizonLabel) " + PullsFormat.signed(wallet.added)).publicText(PullsStyle.muted)
                    PublicFigure("\(wallet.byHorizon)", style: PullsStyle.pullsFigure)
                        .publicRoll(number: Double(wallet.byHorizon))
                }
            }
            .accessibilityElement(children: .combine)
            Picker("Income", selection: Binding(get: { wallet.plan }, set: { plan in
                planTouches += 1
                setPlan(plan)
            })) {
                ForEach(PatchIncomeCalculator.Plan.allCases, id: \.self) { plan in
                    Text(plan.pullsKey).tag(plan)
                }
            }
            .pickerStyle(.segmented)
            .sensoryFeedback(PublicHaptics.segment, trigger: planTouches)
            PullsHorizonSlider(wallet: wallet, horizon: $horizon, commit: commitHorizon)
            HStack(spacing: 6) {
                PullsDot(color: wallet.isSet ? PullsStyle.green : PublicColor.unlit)
                Text(wallet.ratesNote).publicText(PullsStyle.muted)
            }
        }
        .padding(16)
        .publicSurface(.slab())
    }
}

private struct PullsCurrency<Glyph: View>: View {
    let value: Int
    let title: String
    @ViewBuilder let glyph: Glyph

    var body: some View {
        HStack(spacing: 10) {
            glyph.frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 0) {
                PublicFigure(PullsFormat.number(value), style: PullsStyle.walletFigure)
                Text(title).publicText(PullsStyle.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct PullsHorizonSlider: View {
    let wallet: PullsBoard.Wallet
    @Binding var horizon: GameDay?
    let commit: (GameDay) -> Void
    @State private var ticks = 0

    var body: some View {
        let span = max(1, wallet.lastDay.index - wallet.firstDay.index)
        let value = Binding<Double>(
            get: { Double((horizon ?? wallet.horizon).index - wallet.firstDay.index) },
            set: { offset in
                let day = wallet.firstDay.adding(days: Int(offset.rounded()))
                if day != horizon { ticks += 1 }
                horizon = day
            })
        VStack(spacing: 6) {
            Slider(value: value, in: 0...Double(span), step: 1) { editing in
                guard !editing, let horizon else { return }
                commit(horizon)
            }
            .tint(PublicColor.white)
            .sensoryFeedback(PublicHaptics.selection, trigger: ticks)
            .accessibilityLabel("Plan until")
            .accessibilityValue(wallet.horizonLabel)
            let marks = wallet.marks.filter(\.strong) + wallet.marks.filter { !$0.strong }
            PullsTrackLabels(fractions: marks.map { Double($0.day.index - wallet.firstDay.index) / Double(span) }) {
                ForEach(marks, id: \.self) { mark in
                    Text(mark.text)
                        .publicText(mark.strong ? PullsStyle.muted.colored(PublicColor.text) : PullsStyle.caption)
                        .fontWeight(mark.strong ? .bold : .regular)
                        .fixedSize()
                }
            }
            .accessibilityHidden(true)
        }
    }
}

/// Paper `1NHB-1`, `1NOR-1`.
struct PullsShortfallCard: View {
    let shortfall: PullsBoard.Shortfall

    var body: some View {
        let tone = shortfall.covered ? PullsStyle.green : PullsStyle.amber
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        PullsDot(color: tone)
                        Text(shortfall.title).publicText(PullsStyle.cardTitle)
                    }
                    Text(shortfall.detail).publicText(PullsStyle.detail).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 0) {
                    PublicFigure(shortfall.figure, style: PullsStyle.bigStat, color: tone)
                    Text(shortfall.unit).publicText(PullsStyle.caption)
                }
            }
            .accessibilityElement(children: .combine)
            PullsMeter(fraction: shortfall.fraction, tone: .text, rest: shortfall.covered ? nil : .amber)
            VStack(spacing: 0) {
                ForEach(shortfall.suggestions, id: \.self) { suggestion in
                    PullsHairline()
                    HStack {
                        Text(suggestion.title).publicText(PullsStyle.body)
                        Spacer(minLength: 8)
                        Text(suggestion.figure)
                            .publicText(PullsStyle.detail.colored(suggestion.included ? PullsStyle.green : PublicColor.detail))
                            .fontWeight(.semibold)
                    }
                    .frame(minHeight: 40)
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(suggestion.included ? "In your plan" : "")
                }
            }
        }
        .padding(16)
        .publicSurface(.slab())
    }
}
