#if RIDU_PAID_PASS && os(iOS)
import StationDesignKit
import SwiftUI

enum StationIconRecovery: Hashable {
    case nothingToRestore, noNewPacks, pending, unverified, purchaseFailed, restoreFailed, unavailable, purchasesOff

    /// Every expression shares the unlit visor's framing, so it can fade in over `IconStateOff`.
    var expression: String? {
        switch self {
        case .nothingToRestore, .noNewPacks: "IconStateHuh"
        case .pending: "IconStateAsleep"
        case .unverified, .purchaseFailed, .restoreFailed: "IconStateDoubt"
        case .unavailable, .purchasesOff: nil
        }
    }

    var title: String {
        switch self {
        case .nothingToRestore: "Nothing to restore"
        case .noNewPacks: "No new packs"
        case .pending: "Waiting for approval"
        case .unverified: "Couldn’t verify"
        case .purchaseFailed: "Purchase didn’t finish"
        case .restoreFailed: "Couldn’t restore"
        case .unavailable, .purchasesOff: "Store unavailable"
        }
    }

    // Nothing here may say whether the player was charged. Only Apple knows.
    var detail: String {
        switch self {
        case .nothingToRestore: "Not on this Apple Account. Sign in to the account that bought the icons."
        case .noNewPacks: "The packs you own are already unlocked."
        case .pending: "Icons unlock once approved. You can leave this screen."
        case .unverified: "The App Store hasn’t confirmed this purchase. Check again before buying twice."
        case .purchaseFailed, .restoreFailed: "App Store error. Check your connection and try again."
        case .unavailable: "Couldn’t load the price yet. You can still browse every icon."
        case .purchasesOff: "Purchases are off on this iPhone. You can still browse every icon."
        }
    }
}

/// What the sheet shows once a request ends.
enum StationIconOutcome: Equatable {
    case unlocked(Set<StationIconPack>), recovery(StationIconRecovery), unchanged

    /// `owned` is what was unlocked before the request. Only packs beyond it are news.
    init(of operation: StationIconStore.Operation, in store: StationIconStore, owned: Set<StationIconPack>) {
        let new = store.unlockedPacks.subtracting(owned)
        guard new.isEmpty else {
            self = .unlocked(new)
            return
        }
        self = switch store.status {
        case .pending: .recovery(.pending)
        case .unverified: .recovery(.unverified)
        case .failed:
            switch operation {
            case .purchase: .recovery(.purchaseFailed)
            case .restore: .recovery(.restoreFailed)
            case .load: .recovery(.unavailable)
            }
        case .unavailable: .recovery(store.canMakePayments ? .unavailable : .purchasesOff)
        case .restored where operation == .restore: .recovery(.noNewPacks)
        case .nothingToRestore where operation == .restore: .recovery(.nothingToRestore)
        case .revoked where operation == .restore: .recovery(.nothingToRestore)
        case .idle, .unlocked, .restored, .nothingToRestore, .revoked: .unchanged
        }
    }
}

struct StationIconRecoveryView: View {
    let state: StationIconRecovery
    let detail: String
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var lit = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PublicColor.artGround
                .frame(height: 480)
                .overlay {
                    ZStack {
                        visor("IconStateOff")
                        if let expression = state.expression {
                            visor(expression)
                                .opacity(lit ? 1 : 0)
                                .id(expression)
                                .transition(.opacity)
                        }
                    }
                }
                .clipped()
                .overlay(alignment: .bottom) {
                    LinearGradient(stops: [
                        .init(color: PublicColor.artGround.opacity(0), location: 0),
                        .init(color: PublicColor.artGround.opacity(0.8), location: 0.55),
                        .init(color: PublicColor.artGround, location: 0.92),
                    ], startPoint: .top, endPoint: .bottom)
                        .frame(height: 151)
                }
                .padding(.horizontal, -PublicMetric.gutter)
                .padding(.top, -StationIconHeading.drawerTop)
                .accessibilityHidden(true)
            StationIconHeading(title: state.title, detail: detail)
        }
        .onAppear {
            withAnimation(reduced ? PublicMotion.headFade : PublicMotion.fill) { lit = true }
        }
    }

    private func visor(_ name: String) -> some View {
        Image(name, bundle: .main).resizable().scaledToFill()
    }
}

struct StationIconHeading: View {
    /// The content inset `StationDrawer` puts above its scroll body. Full-bleed art cancels it.
    static let drawerTop: CGFloat = 22
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .publicText(PublicTextStyle(34, .bold, tracking: -0.02))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("public.icons.title")
            Text(detail)
                .publicText(PublicTextStyle(16, color: PublicColor.verifyDetail))
                .accessibilityIdentifier("public.icons.detail")
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }
}
#endif
