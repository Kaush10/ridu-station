import StationCore
import StationDesignKit
import SwiftUI

struct PullsWalletCard: View {
    let wallet: PullsBoard.Wallet
    let editWallet: () -> Void
    let forecast: () -> Void
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // The closing fields keep reading their bindings until the fold animation finishes.
    @State private var draft = PullsWalletDraft(PullPlanner())
    @State private var expanded = false
    @State private var saving = false
    @State private var confirmDiscard = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: toggle) {
                HStack(spacing: 12) {
                    PullsWalletTotal(total: expanded ? draft.wallet?.limitedPulls : wallet.now,
                                     breakdown: wallet, editing: expanded)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down")
                        .fixedPublicFont(.symbol(14, .semibold))
                        .foregroundStyle(PublicColor.detail)
                        .rotationEffect(.degrees(!expanded ? 0 : 180))
                        .animation(PublicMotion.unlessReduced(PublicMotion.passLatch, reduceMotion), value: expanded)
                }
                .frame(minHeight: PublicMetric.tap)
                .contentShape(.rect)
            }
            .buttonStyle(EventsPressStyle(feel: nil))
            .accessibilityLabel("Available pulls")
            .accessibilityValue(accessibleTotal)
            .accessibilityHint(!expanded ? "Edit resources and simulation options" : "Collapse the wallet")
            .contextMenu {
                if !expanded {
                    Button("Edit in sheet", systemImage: "square.and.pencil", action: editWallet)
                    Button("Farming forecast", systemImage: "calendar", action: forecast)
                }
            }
            .confirmationDialog("Discard wallet changes?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard changes", role: .destructive, action: close)
            }

            if expanded {
                VStack(alignment: .leading, spacing: 12) {
                    PullsHairline()
                    PullsWalletFields(draft: $draft)
                    PullsHairline()
                    forecastRow
                    PullsWalletActions(draft: draft, saving: $saving, close: close)
                }
                .transition(reduceMotion ? .opacity : .asymmetric(
                    insertion: .offset(y: -8).combined(with: .opacity), removal: .opacity))
            }
        }
        .disabled(saving)
        .sensoryFeedback(trigger: expanded) { _, opened in
            opened ? PublicHaptics.passOpen : PublicHaptics.passTuck
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .publicSurface(.slab())
        .onChange(of: station.inputs.uid) { expanded = false }
    }

    private var accessibleTotal: String {
        if expanded {
            return draft.wallet.map { "\($0.limitedPulls) pulls, expanded" } ?? "Check your balances"
        }
        return "\(wallet.now) pulls, \(wallet.polychromes) Polychromes, \(wallet.encrypted) Encrypted Master Tapes, collapsed"
    }

    private var forecastRow: some View {
        Button(action: forecast) {
            HStack(spacing: 10) {
                Image(systemName: "calendar")
                VStack(alignment: .leading, spacing: 2) {
                    Text("Farming forecast").publicText(PullsStyle.cardTitle)
                    if draft.isDirty {
                        Text("Based on your saved wallet").publicText(PullsStyle.muted)
                    } else {
                        Text(wallet.selectedIncome?.pullsTitle ?? "Wallet only").publicText(PullsStyle.muted)
                    }
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(PullsFormat.number(wallet.byHorizon)) by \(wallet.horizonLabel)")
                        .publicText(PullsStyle.incomeAmount)
                    Text("\(PullsFormat.signed(wallet.added)) pulls").publicText(PullsStyle.detail, color: PullsStyle.green)
                }
                Image(systemName: "chevron.right").fixedPublicFont(.symbol(12, .semibold))
            }
            .foregroundStyle(PublicColor.detail)
            .frame(minHeight: PublicMetric.tap)
            .contentShape(.rect)
        }
        .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
        .accessibilityHint("Change the date and income plan")
    }

    private func toggle() {
        if expanded {
            if draft.isDirty { confirmDiscard = true } else { close() }
        } else {
            draft = PullsWalletDraft(station.inputs.archive.plans.planner(of: station.inputs.uid))
            withAnimation(PublicMotion.unlessReduced(TodayMotion.pace(PublicMotion.deckMorph), reduceMotion)) {
                expanded = true
            }
        }
    }

    private func close() {
        withAnimation(PublicMotion.unlessReduced(TodayMotion.pace(PublicMotion.deckMorph), reduceMotion)) {
            expanded = false
        }
    }
}

struct PullsWalletTotal: View {
    let total: Int?
    var breakdown: PullsBoard.Wallet?
    var editing = false

    var body: some View {
        HStack(spacing: 12) {
            Text(total.map(PullsFormat.number) ?? "—")
                .publicText(PullsStyle.pullsFigure)
                .lineLimit(1)
                .minimumScaleFactor(0.45)
                .publicRoll(number: Double(total ?? 0))
            VStack(alignment: .leading, spacing: 1) {
                Text("Available pulls").publicText(PullsStyle.rowTitle).lineLimit(1).minimumScaleFactor(0.75)
                if let wallet = breakdown {
                    if editing {
                        Text(wallet.setLabel).publicText(PullsStyle.muted)
                    } else if wallet.isSet {
                        HStack(spacing: 5) {
                            PolychromeGlyph().frame(width: 18, height: 18)
                            Text(PullsFormat.number(wallet.polychromes))
                            PullsTapeGlyph(encrypted: true).frame(width: 16, height: 16).padding(.leading, 6)
                            Text(PullsFormat.number(wallet.encrypted))
                        }
                        .publicText(PullsStyle.detail)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    } else {
                        Text("Add your resources").publicText(PullsStyle.detail)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
