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
                submit(lookup, uid: uid)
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
            return "Enter your in-game UID to load a public showcase."
        }
        return "\(EventsFormat.regionName(region)) server · public Enka showcase"
    }

    private func failureDetail(_ error: EnkaError) -> String {
        switch error {
        case .offline, .network: "Check your connection and try again."
        case .playerNotFound, .invalidUID: "Check the UID, or show agents on your in-game profile."
        case .unavailable, .rateLimited, .serverError, .unexpectedStatus, .malformedResponse: "Try again in a moment."
        }
    }

    @ViewBuilder private func result(_ lookup: PublicUIDLookup) -> some View {
        switch lookup {
        case .editing, .looking, .added:
            EmptyView()
        case .found(let showcase):
            let builds = showcase.builds.count
            AccountList {
                AccountRow(title: showcase.player.nickname,
                           detail: "Inter-Knot Lv \(showcase.player.interKnotLevel) · \(builds) showcase \(builds == 1 ? "build" : "builds")",
                           lamp: .green)
            }
            if saveFailed {
                Text("Couldn't save this Proxy. Try again.")
                    .publicText(PublicTextStyle(14, color: PublicColor.amber))
            }
        case .failed(_, let error):
            AccountRow(title: AccountBoard.enkaProblem(error),
                       detail: failureDetail(error),
                       lamp: error == .offline ? .red : .amber)
        }
    }

    /// One physical key stays in the drawer as the result above it changes.
    private func submit(_ lookup: PublicUIDLookup, uid: GameUID?) -> some View {
        let key: (String, PublicKeyPhase) = switch lookup {
        case .editing: ("Look up", .ready)
        case .looking: ("Loading Enka showcase…", .working)
        case .found: station.isChangingAccount ? ("Adding…", .working) : ("Add Proxy", .ready)
        case .failed: ("Try again", .ready)
        case .added: ("Proxy added", .confirmed)
        }
        return Button(key.0) {
            switch lookup {
            case .editing: lookUp(uid)
            case .failed(let previous, _):
                station.editUID()
                lookUp(previous)
            case .found:
                saveFailed = false
                Task {
                    await station.addLookedUpProxy()
                    if case .found = station.uidLookup { saveFailed = true }
                }
            case .looking, .added: break
            }
        }
        .buttonStyle(AccountKeyStyle(kind: .lit, size: .slab(50), phase: key.1))
        .disabled(key.1 != .ready || (lookup == .editing && uid == nil))
    }

    private func lookUp(_ uid: GameUID?) {
        guard let uid, station.uidLookup == .editing else { return }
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
