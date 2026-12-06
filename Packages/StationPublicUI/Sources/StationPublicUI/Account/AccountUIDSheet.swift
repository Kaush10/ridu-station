import StationCore
import StationDesignKit
import SwiftUI

struct AccountUIDSheet: View {
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        let lookup = station.uidLookup
        let uid = PublicUIDLookup.uid(from: text)
        StationDrawer(.fitted) {
            StationDrawerHeader("Showcase UID")
            VStack(alignment: .leading, spacing: 14) {
                TextField("UID", text: $text)
                    .publicText(PublicTextStyle(22, .bold, expanded: true, tracking: -0.02, tabular: true))
                    .keyboardTypeNumber()
                    .focused($focused)
                    .submitLabel(.search)
                    .onSubmit { lookUp(uid) }
                    .onChange(of: text) { station.editUID() }
                    .padding(EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14))
                    .publicSurface(.well(radius: PublicRadius.instrument))
                let uidError = PublicUIDLookup.errorMessage(for: text)
                Text(uidError ?? hint(uid))
                    .publicText(PublicTextStyle(12.5, color: uidError == nil ? PublicColor.muted : PublicColor.amber))
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
                result(lookup)
            }
            .animation(PublicMotion.unlessReduced(PublicMotion.reveal, reduceMotion), value: lookup)
        }
        .task {
            station.resetUIDLookup()
            focused = true
        }
        .onChange(of: lookup) { _, now in
            if case .added = now { dismiss() }
        }
        .sensoryFeedback(PublicHaptics.success, trigger: lookup) { _, now in
            if case .added = now { true } else { false }
        }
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
            Button("Add Proxy") { Task { await station.addLookedUpProxy() } }
                .buttonStyle(AccountKeyStyle(kind: .lit, size: .slab(50)))
        case .failed(_, let error):
            AccountRow(title: AccountBoard.enkaProblem(error), detail: "Check the UID, or show agents on your in-game profile.",
                       lamp: error == .offline ? .red : .amber)
        }
    }

    private func lookUp(_ uid: GameUID?) {
        guard let uid else { return }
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
