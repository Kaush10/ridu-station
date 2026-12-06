import StationCore
import StationDesignKit
import SwiftUI

struct PullsWalletCard: View {
    let wallet: PullsBoard.Wallet
    let editWallet: () -> Void
    let forecast: () -> Void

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
            Button(action: forecast) {
                HStack(spacing: 8) {
                    Text("Now").publicText(PullsStyle.caption.colored(wallet.horizon == wallet.firstDay
                                                                      ? PublicColor.white : PublicColor.muted))
                    ForEach(PatchIncomeCalculator.Plan.allCases, id: \.self) { plan in
                        Text(plan.pullsKey).publicText(PullsStyle.caption.colored(plan == wallet.plan
                                                                               ? PublicColor.white : PublicColor.muted))
                    }
                    Spacer(minLength: 0)
                    Text(wallet.horizonLabel).publicText(PullsStyle.caption).stationDisplayStamp()
                    Image(systemName: "chevron.right").foregroundStyle(PublicColor.muted)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(PullsPressStyle())
            .accessibilityLabel("Farming Forecast Breakdown")
            .accessibilityValue(wallet.plan.pullsTitle + " · " + wallet.horizonLabel)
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
