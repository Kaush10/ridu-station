import StationDesignKit
import SwiftUI

struct AccountColdStart: View {
    let board: AccountBoard
    @Binding var open: PublicAccountPage?
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private enum Retry { case idle, checking, failed }
    @State private var retry = Retry.idle

    private var message: String {
        guard board.isOffline else {
            return "Sign in for Battery, daily tasks and your roster, or use a public showcase UID."
        }
        return retry == .failed ? "Still offline. Check your connection and try again."
            : "Go online to sign in, or browse as a guest."
    }

    var body: some View {
        VStack(spacing: 16) {
            StationGlyphCard(systemName: "person.text.rectangle", minimumDisplay: 130, title: "Welcome, Proxy",
                             message: message) {
                keys
            }
            .animation(PublicMotion.unlessReduced(PublicMotion.reveal, reduceMotion), value: board.isOffline)

            Button("Browse as guest") { dismiss() }
                .buttonStyle(.plain)
                .publicText(PublicTextStyle(15, color: PublicColor.detail))
                .frame(minHeight: PublicMetric.tap)
            AccountPrivacyNotice().padding(.horizontal, 4)
        }
        .padding(.top, 8)
    }

    @ViewBuilder private var keys: some View {
        if board.isOffline {
            let retrying = retry == .checking
            Button(retrying ? "Checking…" : "Try again") {
                guard !retrying else { return }
                retry = .checking
                Task {
                    await station.retryConnection()
                    retry = station.inputs.isOffline ? .failed : .idle
                }
            }
            .buttonStyle(AccountKeyStyle(kind: .lit, size: .slab(50), phase: retrying ? .working : .ready))
            .disabled(retrying)
        } else {
            VStack(spacing: 10) {
                Button("Sign in with HoYoLAB") { open = .signIn }
                    .buttonStyle(AccountKeyStyle(kind: .lit, size: .slab(50)))
                Button("Use a showcase UID") { open = .uid }
                    .buttonStyle(AccountKeyStyle(kind: .metal, size: .slab(50)))
            }
        }
    }
}
