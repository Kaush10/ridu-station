import StationDesignKit
import SwiftUI

struct AccountColdStart: View {
    let board: AccountBoard
    @Binding var open: PublicAccountPage?
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var retrying = false

    var body: some View {
        VStack(spacing: 16) {
            StationGlyphCard(systemName: "person.text.rectangle", minimumDisplay: 130, title: "Welcome, Proxy",
                             message: board.isOffline
                                 ? "Connect to the internet to link an account, or explore as a guest."
                                 : "Sign in for Battery, daily tasks and your full roster. A UID shows your public showcase.") {
                keys
            }
            .animation(PublicMotion.unlessReduced(PublicMotion.reveal, reduceMotion), value: board.isOffline)

            Button("Browse as guest") { dismiss() }
                .buttonStyle(.publicKey(.metal, fillsWidth: true))
            Text("Sign in on HoYoLAB’s own page. Ridu Station keeps the session on this iPhone and never sees your password.")
                .publicText(PublicTextStyle(13, color: PublicColor.detail))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
            AccountPrivacyNotice().padding(.horizontal, 4)
        }
        .padding(.top, 8)
    }

    @ViewBuilder private var keys: some View {
        if board.isOffline {
            Button {
                guard !retrying else { return }
                retrying = true
                Task {
                    await station.refresh()
                    retrying = false
                }
            } label: {
                if retrying {
                    ProgressView().tint(PublicColor.onLit).accessibilityLabel("Checking connection")
                } else {
                    Text("Try again")
                }
            }
            .buttonStyle(AccountKeyStyle(kind: .lit, size: .slab(50)))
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
