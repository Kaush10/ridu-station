import StationDesignKit
import SwiftUI

/// Paper `1INB-1`, `1KCK-1`.
struct AccountColdStart: View {
    let board: AccountBoard
    @Binding var open: PublicAccountPage?
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var retrying = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 28) {
                Text("ZZZ Station").publicText(PublicTextStyle(34, .bold, expanded: true, tracking: -0.02, maxScale: 1.3))
                    .accessibilityAddTraits(.isHeader)
                PublicSlab {
                    VStack(alignment: .leading, spacing: 14) {
                        kicker.padding(.horizontal, 4)
                        Text(board.isOffline ? "Turn off Airplane Mode or join Wi-Fi to reach HoYoLAB."
                                             : "Battery, dailies and endgame come from HoYoLAB. Builds can come from an Enka showcase alone.")
                            .publicText(PublicTextStyle(14, color: PublicColor.detail))
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 4)
                        keys
                    }
                }
                .animation(PublicMotion.unlessReduced(PublicMotion.reveal, reduceMotion), value: board.isOffline)
                Text(board.isOffline ? "Once linked, the app opens offline on the last read and counts battery on the phone."
                                     : "You sign in on HoYoLAB's own page. This app keeps the session, never the password.")
                    .publicText(PublicTextStyle(12.5, color: PublicColor.muted))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
            .padding(EdgeInsets(top: 0, leading: PublicMetric.gutter, bottom: 96, trailing: PublicMetric.gutter))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(PublicColor.ground)
        .preferredColorScheme(.dark)
    }

    private var kicker: some View {
        HStack(spacing: 10) {
            Text(board.isOffline ? "YOU'RE OFFLINE" : "LINK YOUR PROXY").publicText(PublicType.kicker)
            Spacer(minLength: 8)
            if board.isOffline {
                AccountLamp(lamp: .red, size: 10)
            } else {
                HStack(spacing: 8) {
                    ForEach(0..<4, id: \.self) { _ in PublicBulbLamp(lit: false) }
                }
                .accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder private var keys: some View {
        if board.isOffline {
            Button("Try again") {
                retrying = true
                Task {
                    await station.refresh()
                    retrying = false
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
