import StationCore
import StationDesignKit
import SwiftUI

struct PullsWalletFields: View {
    @Binding var draft: PullsWalletDraft
    let horizon: String
    @FocusState private var focused: String?
    @State private var showOther = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Available pulls", selection: $draft.manual) {
                Text("Resources").tag(false)
                Text("Pull total").tag(true)
            }
            .pickerStyle(.segmented)
            .controlSize(.large)
            .disabled(draft.wallet == nil)
            .sensoryFeedback(PublicHaptics.segment, trigger: draft.manual)
            .onChange(of: draft.manual) { focused = nil }
            .padding(.bottom, 8)

            if draft.manual {
                PullsBalanceField("Available pulls", $draft.manualText, $focused)
                if let wallet = draft.wallet {
                    let poly = PullsFormat.number(wallet.polychromes)
                    let tapes = PullsFormat.number(wallet.encryptedMasterTapes)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(poly) Polychromes + \(tapes) encrypted tapes").publicText(PullsStyle.cardTitle)
                        Text("Switch to Resources to edit the split.").publicText(.budgetNote)
                    }
                }
            } else {
                PullsBalanceField("Polychromes", $draft.polychromes, $focused) { PolychromeGlyph() }
                PullsBalanceField("Encrypted tapes", $draft.encrypted, $focused) { PullsTapeGlyph(encrypted: true) }
                Text("\(PullWallet.polychromesPerPull) Polychromes or 1 tape per pull.")
                    .publicText(.budgetNote)
            }

            if draft.wallet == nil {
                Text(draft.validSignal ? "Enter 0 or more for each balance."
                     : "Check Residual Signal in Simulate cashback.")
                    .publicText(PullsStyle.detail, color: PullsStyle.amber)
            }

            otherBalances
            PullsHairline()
            VStack(spacing: 8) {
                NavigationLink(value: PullsBudgetPage.cashback) {
                    PullsBudgetRow(title: "Simulate cashback", value: draft.cashback ? "On" : "Off")
                }
                NavigationLink(value: PullsBudgetPage.forecast) {
                    PullsBudgetRow(title: "Income forecast", value: horizon)
                }
                .disabled(draft.wallet == nil)
            }
            .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
        }
        .animation(PublicMotion.unlessReduced(PublicMotion.unfold, reduceMotion), value: draft.manual)
        .budgetKeyboard($focused)
    }

    private var otherBalances: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                focused = nil
                withAnimation(PublicMotion.unlessReduced(PublicMotion.unfold, reduceMotion)) {
                    showOther.toggle()
                }
            } label: {
                let count = [draft.master, draft.boopons].filter { (Int($0) ?? 0) > 0 }.count
                PullsBudgetRow(title: "Other balances", value: count.formatted(), expanded: showOther)
            }
            .buttonStyle(EventsPressStyle(feel: PublicHaptics.selection))
            .accessibilityValue(showOther ? "Expanded" : "Collapsed")

            if showOther {
                PullsBalanceField("Master Tapes", $draft.master, $focused)
                PullsBalanceField("Boopons", $draft.boopons, $focused)
            }
        }
    }
}

struct PullsBudgetRow: View {
    let title: String
    let value: String
    var expanded: Bool?

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).publicText(PublicTextStyle(16, .medium))
                if expanded == true { Text("Excluded from limited pulls").publicText(.budgetNote) }
            }
            Spacer(minLength: 0)
            if expanded != true {
                Text(value).publicText(PublicTextStyle(15, .medium, color: PublicColor.detail))
            }
            Group {
                if let expanded {
                    StationDisclosure(expanded: expanded)
                } else {
                    Image(systemName: "chevron.right").fixedPublicFont(.symbol(14, .semibold))
                }
            }
            .foregroundStyle(PublicColor.detail)
            .frame(width: 15)
        }
        .frame(minHeight: 50)
        .contentShape(.rect)
    }
}

struct PullsCashbackFields: View {
    @Binding var draft: PullsWalletDraft
    let budget: Int
    @Environment(PublicStation.self) private var station
    @FocusState private var focused: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Simulate cashback", isOn: $draft.cashback)
                    .publicText(PublicType.sheetTitle)
                    .frame(minHeight: PublicMetric.tap)
                Text("\(PullWallet.residualSignalPerPull) Residual Signal funds 1 tape. Your balance isn’t spent.")
                    .publicText(PublicTextStyle(15, color: PublicColor.detail))
                    .fixedSize(horizontal: false, vertical: true)
            }
            PullsBalanceField("Residual Signal", $draft.signal, $focused) {
                Image(systemName: "sparkles").foregroundStyle(PullsStyle.cashback)
            }
            if !draft.validSignal {
                Text("Enter 0 to \(PullsFormat.number(PullsWalletDraft.signalLimit)) Residual Signal.")
                    .publicText(PullsStyle.detail, color: PullsStyle.amber)
            }
            PullsHairline()
            profile.disabled(!draft.cashback)
            // Wallet, horizon and cashback edits move the marker but never change the raw curve.
            if let raw = station.pullsBoard().odds?.raw, !raw.isEmpty {
                HStack {
                    Text("Without cashback").publicText(.budgetNote)
                    Spacer()
                    Text("\(PullsFormat.odds(raw[min(budget, raw.count - 1)])) chance")
                        .publicText(PullsStyle.cardTitle)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .tint(PullsStyle.green)
        .budgetKeyboard($focused)
    }

    private var profile: some View {
        let share = draft.profile.m6ARankShare
        let percent = share.formatted(.percent.precision(.fractionLength(0)))
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("A-rank agents at M6").publicText(PullsStyle.rowTitle)
                Spacer()
                Text(percent).publicText(PublicType.sheetTitle, color: PullsStyle.green)
            }
            .accessibilityHidden(true)
            Slider(value: Binding(get: { draft.profile.m6ARankShare },
                                  set: { draft.profile = .custom(m6ARankShare: $0) }),
                   in: 0...1, step: 0.05)
                .accessibilityLabel("Share of A-rank agents at M6")
                .accessibilityValue(percent)
                .accessibilityHint("Share of A-rank agents at M6.")
                .sensoryFeedback(PublicHaptics.selection, trigger: share)
        }
    }
}

private struct PullsBalanceField<Glyph: View>: View {
    let title: String
    @Binding var text: String
    @Environment(\.dynamicTypeSize) private var typeSize
    let focus: FocusState<String?>.Binding
    let glyph: Glyph

    init(_ title: String, _ text: Binding<String>, _ focus: FocusState<String?>.Binding,
         @ViewBuilder glyph: () -> Glyph = { EmptyView() }) {
        self.title = title
        _text = text
        self.focus = focus
        self.glyph = glyph()
    }

    var body: some View {
        let layout = typeSize.publicStacks ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                                           : AnyLayout(HStackLayout(spacing: 10))
        layout {
            HStack(spacing: 10) {
                if Glyph.self != EmptyView.self {
                    glyph.frame(width: 24, height: 24)
                }
                Text(title).publicText(PublicTextStyle(16, .medium))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityHidden(true)
            TextField("0", text: Binding(get: {
                if focus.wrappedValue != title, let count = Int(text) { return PullsFormat.number(count) }
                return text
            }, set: { text = $0 }))
                .textFieldStyle(.plain)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .focused(focus, equals: title)
                .multilineTextAlignment(.trailing)
                .publicText(PublicTextStyle(17, .semibold, tabular: true))
                .padding(.horizontal, 14)
                .frame(minWidth: 88, maxWidth: typeSize.publicStacks ? .infinity : 122, minHeight: 45)
                .publicSurface(.instrumentWell(radius: PublicRadius.well))
                .accessibilityLabel(title)
        }
    }
}

extension PublicTextStyle {
    static let budgetNote = PublicTextStyle(14, color: PublicColor.detail)
}

private extension View {
    func budgetKeyboard(_ focus: FocusState<String?>.Binding) -> some View {
        #if os(iOS)
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focus.wrappedValue = nil }
            }
        }
        #else
        self
        #endif
    }
}
