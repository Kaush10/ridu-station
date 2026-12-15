import StationCore
import StationDesignKit
import SwiftUI

struct AccountUIDSheet: View {
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var text = ""
    @FocusState private var focused: Bool
    @State private var saveFailed = false

    var body: some View {
        let lookup = station.uidLookup
        let uid = PublicUIDLookup.uid(from: text)
        StationDrawer(.fitted, dismissDisabled: station.isChangingAccount) {
            StationDrawerHeader("Showcase UID")
            VStack(alignment: .leading, spacing: 14) {
                TextField("UID", text: $text)
                    .publicText(PublicTextStyle(22, .bold, expanded: true, tracking: -0.02, tabular: true))
                    .keyboardTypeNumber()
                    .focused($focused)
                    .submitLabel(.search)
                    .onSubmit { lookUp(uid) }
                    .onChange(of: text) {
                        saveFailed = false
                        station.editUID()
                    }
                    .padding(EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14))
                    .publicSurface(.well(radius: PublicRadius.instrument))
                let uidError = PublicUIDLookup.errorMessage(for: text)
                Text(uidError ?? hint(uid))
                    .publicText(PublicTextStyle(12.5, color: uidError == nil ? PublicColor.muted : PublicColor.amber))
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
                result(lookup)
            }
            .disabled(station.isChangingAccount)
            .animation(PublicMotion.unlessReduced(PublicMotion.reveal, reduceMotion), value: lookup)
        }
        .task {
            station.resetUIDLookup()
            focused = true
        }
        .onChange(of: lookup) { _, now in
            if case .added = now { dismiss() }
        }
        .sensoryFeedback(trigger: lookup) { old, now in
            switch (old, now) {
            case (.looking, .failed): PublicHaptics.failure
            case (.found, .added): PublicHaptics.success
            default: nil
            }
        }
        .sensoryFeedback(PublicHaptics.failure, trigger: saveFailed) { _, failed in failed }
    }

    private func hint(_ uid: GameUID?) -> String {
        guard let region = uid?.region else {
            return "Your UID is on your in-game profile card. Its first digits name the server."
        }
        return "\(EventsFormat.regionName(region)) server · builds from the Enka showcase on your profile"
    }

    @ViewBuilder private func result(_ lookup: PublicUIDLookup) -> some View {
        switch lookup {
        case .editing, .added:
            Button("Look up") { lookUp(PublicUIDLookup.uid(from: text)) }
                .buttonStyle(AccountKeyStyle(kind: .lit, size: .slab(50)))
                .disabled(PublicUIDLookup.uid(from: text) == nil || station.inputs.isOffline)
        case .looking:
            HStack(spacing: 10) {
                ProgressView().controlSize(.small).tint(PublicColor.detail)
                Text("Reading the Enka showcase…").publicText(PublicTextStyle(15, .medium))
            }
            .frame(maxWidth: .infinity, minHeight: 50)
        case .found(let showcase):
            AccountList {
                AccountRow(title: showcase.player.nickname,
                           detail: "Inter-Knot Lv \(showcase.player.interKnotLevel) · \(showcase.builds.count) showcase builds",
                           lamp: .green)
            }
            if saveFailed {
                Text("Couldn’t save this Proxy. Try again.")
                    .publicText(PublicTextStyle(14, color: PublicColor.amber))
            }
            Button(station.isChangingAccount ? "Adding Proxy…" : "Add Proxy") {
                saveFailed = false
                Task {
                    await station.addLookedUpProxy()
                    if case .found = station.uidLookup { saveFailed = true }
                }
            }
            .buttonStyle(AccountKeyStyle(kind: .lit, size: .slab(50)))
        case .failed(let uid, let error):
            AccountRow(title: AccountBoard.enkaProblem(error),
                       detail: error == .offline ? "Check your connection and try again."
                           : "Check the UID, or show agents on your in-game profile.",
                       lamp: error == .offline ? .red : .amber)
            Button("Try again") {
                station.editUID()
                lookUp(uid)
            }
            .buttonStyle(AccountKeyStyle(kind: .lit, size: .slab(50)))
            .disabled(station.inputs.isOffline)
        }
    }

    private func lookUp(_ uid: GameUID?) {
        guard let uid, station.uidLookup == .editing, !station.inputs.isOffline else { return }
        focused = false
        Task { await station.lookUpUID(uid) }
    }
}

private extension View {
    func keyboardTypeNumber() -> some View {
        #if os(iOS)
        keyboardType(.numberPad)
        #else
        self
        #endif
    }
}
