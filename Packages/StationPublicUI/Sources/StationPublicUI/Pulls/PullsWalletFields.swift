import StationCore
import StationDesignKit
import SwiftUI

struct PullsWalletFields: View {
    @Binding var draft: PullsWalletDraft
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: String?
    @State private var showOther = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Available pulls", selection: $draft.manual) {
                Text("Calculator").tag(false)
                Text("Manual").tag(true)
            }
            .pickerStyle(.segmented)
            .disabled(draft.wallet == nil)
            .sensoryFeedback(PublicHaptics.segment, trigger: draft.manual)
            .onChange(of: draft.manual) { focused = nil }

            if draft.manual {
                field("Limited pulls", $draft.manualText) { PullsTapeGlyph(encrypted: true) }
                if let wallet = draft.wallet {
                    let poly = PullsFormat.number(wallet.polychromes)
                    let tapes = PullsFormat.number(wallet.encryptedMasterTapes)
                    Text("Saves \(poly) Polychromes and \(tapes) Encrypted Master Tapes. Reducing the total uses tapes first.")
                        .publicText(PullsStyle.detail)
                }
            } else {
                field("Polychromes", $draft.polychromes) { PolychromeGlyph() }
                field("Encrypted Master Tapes", $draft.encrypted) { PullsTapeGlyph(encrypted: true) }
                Text("Each limited pull costs \(PullWallet.polychromesPerPull) Polychromes or one Encrypted Master Tape.")
                    .publicText(PullsStyle.detail)
            }

            DisclosureGroup(isExpanded: $showOther) {
                VStack(alignment: .leading, spacing: 10) {
                    field("Master Tapes", $draft.master) { PullsTapeGlyph(encrypted: false) }
                    field("Boopons", $draft.boopons) { PullsBooponGlyph() }
                    Text("These count only toward Stable and Bangboo searches.").publicText(PullsStyle.detail)
                }
                .padding(.top, 6)
            } label: {
                Text("Other balances").publicText(PullsStyle.cardTitle).frame(minHeight: PublicMetric.tap)
            }
            .tint(PublicColor.detail)
            .sensoryFeedback(PublicHaptics.selection, trigger: showOther)

            PullsHairline()
            Toggle("Cashback", isOn: $draft.cashback)
                .publicText(PullsStyle.rowTitle)
                .tint(PullsStyle.cashback)
                .frame(minHeight: PublicMetric.tap)
            let rate = PullWallet.residualSignalPerPull
            Text("The simulator trades every \(rate) Residual Signal you have or earn for one extra pull. Your balance stays the same.")
                .publicText(PullsStyle.detail)

            if draft.cashback || !draft.validSignal {
                field("Residual Signal", $draft.signal) {
                    Image(systemName: "sparkles").foregroundStyle(PullsStyle.cashback)
                }
                if draft.cashback { profile }
            }

            if draft.wallet == nil {
                Text(draft.validSignal ? "Enter a whole number of zero or more for each balance."
                     : "Enter between 0 and \(PullsFormat.number(PullsWalletDraft.signalLimit)) Residual Signal.")
                    .publicText(PullsStyle.detail, color: PullsStyle.amber)
            }
        }
        .animation(PublicMotion.unlessReduced(PublicMotion.unfold, reduceMotion), value: draft.manual)
        .animation(PublicMotion.unlessReduced(PublicMotion.deckMorph, reduceMotion), value: draft.cashback)
        #if os(iOS)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focused = nil }
            }
        }
        #endif
    }

    private var profile: some View {
        let share = draft.profile.m6ARankShare
        let percent = share.formatted(.percent.precision(.fractionLength(0)))
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("A-rank agents at M6").publicText(PullsStyle.cardTitle)
                Spacer()
                Text(percent).publicText(PullsStyle.incomeAmount)
            }
            .accessibilityHidden(true)
            Slider(value: Binding(get: { draft.profile.m6ARankShare },
                                  set: { draft.profile = .custom(m6ARankShare: $0) }),
                   in: 0...1, step: 0.05)
                .tint(PullsStyle.cashback)
                .accessibilityLabel("Share of A-rank agents at M6")
                .accessibilityValue(percent)
                .sensoryFeedback(PublicHaptics.selection, trigger: share)
            let payout = ResidualSignalPayout.aRankM6
            let base = ResidualSignalPayout.aRankNonM6
            Text("Estimate the share at max Mindscape. Each repeat of one of these agents gives \(payout) Signal instead of \(base).")
                .publicText(PullsStyle.detail)
        }
    }

    private func field<Glyph: View>(_ title: String, _ value: Binding<String>, @ViewBuilder glyph: () -> Glyph)
        -> some View {
        HStack(spacing: 10) {
            glyph().frame(width: 23, height: 23).accessibilityHidden(true)
            Text(title).publicText(PullsStyle.body).accessibilityHidden(true)
            Spacer(minLength: 0)
            TextField("0", text: value)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .focused($focused, equals: title)
                .multilineTextAlignment(.trailing)
                .publicText(PullsStyle.incomeAmount)
                .padding(.horizontal, 12)
                .frame(minWidth: 88, maxWidth: 116, minHeight: PublicMetric.tap)
                .publicSurface(.well(radius: PublicRadius.well))
                .accessibilityLabel(title)
        }
    }
}

struct PullsWalletActions: View {
    let draft: PullsWalletDraft
    @Binding var saving: Bool
    let close: () -> Void
    @Environment(PublicStation.self) private var station
    @State private var failed = false

    var body: some View {
        HStack(spacing: 10) {
            Button("Cancel", role: .cancel, action: close)
                .buttonStyle(PullsStyle.sheetKey(.metal))
            Button(saving ? "Saving…" : "Save", action: save)
                .buttonStyle(PullsStyle.sheetKey(.lit, working: saving))
                .disabled(draft.wallet == nil)
        }
        .disabled(saving)
        .alert("Couldn’t save changes", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Check your archive in Settings and try again.")
        }
        .sensoryFeedback(PublicHaptics.failure, trigger: failed) { _, failure in failure }
    }

    private func save() {
        guard !saving else { return }
        saving = true
        Task {
            let saved = await draft.save(to: station)
            StationSound.play(saved ? .latch : .softError)
            saving = false
            if saved { close() } else { failed = true }
        }
    }
}
