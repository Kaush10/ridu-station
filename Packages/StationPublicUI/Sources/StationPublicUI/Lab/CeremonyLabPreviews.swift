#if DEBUG || TESTFLIGHT
import Foundation
import StationDesignKit
import SwiftUI

enum CeremonyLabRoute: Hashable, Identifiable {
    case firstSignal, keys
    case account(CeremonyLabAccountState)
    #if RIDU_PAID_PASS
    case icon(CeremonyLabIconState)
    #endif

    struct Group: Identifiable {
        let title: String
        let routes: [CeremonyLabRoute]
        var id: String { title }
    }

    var id: Self { self }

    var title: String {
        switch self {
        case .firstSignal: "First Signal"
        case .keys: "Aluminum and graphite"
        case .account(let state): state.title
        #if RIDU_PAID_PASS
        case .icon(let state): state.title
        #endif
        }
    }

    var fillsScreen: Bool {
        #if RIDU_PAID_PASS
        if self == .icon(.inspector) { return true }
        #endif
        return self == .firstSignal
    }

    static func groups(hasIcons: Bool) -> [Group] {
        let accounts = [
            Group(title: "Onboarding", routes: [.firstSignal, .keys, .account(.welcome), .account(.showcaseUID)]),
            Group(title: "Sign-in", routes: [
                .account(.chooseProxy), .account(.captcha), .account(.notSignedIn), .account(.missingRecords),
                .account(.noZenlessAccount), .account(.offline), .account(.pageFailed), .account(.saveFailed),
            ]),
            Group(title: "Verification", routes: [.account(.verifyAccount), .account(.privateChronicle)]),
        ]
        #if RIDU_PAID_PASS
        if hasIcons { return accounts + [Group(title: "App icons", routes: CeremonyLabIconState.allCases.map(Self.icon))] }
        #endif
        return accounts
    }
}

/// Opens screens that otherwise need a fresh install, a failed sign-in or an App Store purchase.
struct CeremonyLabPreviews: View {
    @State private var route = CeremonyLabRoute.firstSignal
    @State private var sheet: CeremonyLabRoute?
    @State private var cover: CeremonyLabRoute?

    private var hasIcons: Bool {
        #if RIDU_PAID_PASS && os(iOS)
        !StationIcon.collection.isEmpty
        #else
        false
        #endif
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LabeledContent {
                Picker("Screen", selection: $route) {
                    ForEach(CeremonyLabRoute.groups(hasIcons: hasIcons)) { group in
                        Section(group.title) {
                            ForEach(group.routes) { Text($0.title).tag($0) }
                        }
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .tint(PublicColor.text)
                .accessibilityIdentifier("public.lab.route")
            } label: {
                Text("Screen").publicText(PublicType.rowTitle)
            }
            .frame(minHeight: PublicMetric.tap)
            #if RIDU_PAID_PASS
            if !hasIcons {
                Text("This build has no icon pack, so the app icon screens are off.").publicText(PublicType.detail)
            }
            #endif
            Button("Open Screen", action: open)
                .buttonStyle(.publicKey(.lit, fillsWidth: true))
                .accessibilityIdentifier("public.lab.open")
        }
        .sheet(item: $sheet) { preview($0) }
        #if os(iOS)
        .fullScreenCover(item: $cover) { preview($0) }
        #endif
    }

    private func open() {
        #if RIDU_PAID_PASS && os(iOS)
        CeremonyLabIconReplay.forgetLastRun()
        #endif
        if route.fillsScreen { cover = route } else { sheet = route }
    }

    @ViewBuilder private func preview(_ route: CeremonyLabRoute) -> some View {
        switch route {
        case .account(let state):
            CeremonyLabAccountReplay(state)
        #if os(iOS)
        case .keys: CeremonyLabKeys()
        case .firstSignal:
            FirstSignalView(root: nil)
        #else
        case .firstSignal, .keys:
            EmptyView()
        #endif
        #if RIDU_PAID_PASS
        case .icon(let state):
            #if os(iOS)
            if let icon = StationIcon.collection.dropFirst().first {
                CeremonyLabIconReplay(state, icon: icon)
            }
            #else
            EmptyView()
            #endif
        #endif
        }
    }
}

#if RIDU_PAID_PASS
enum CeremonyLabIconState: String, CaseIterable {
    case packs, buy, supporter, partial, pending, purchaseFailed, unverified, restoreFailed, nothingToRestore, storeUnavailable, purchasesOff
    case unlocked, change, changeFailed, refunded, inspector

    var title: String {
        switch self {
        case .packs: "Icon packs"
        case .buy: "Pack preview"
        case .supporter: "Station Supporter"
        case .partial: "One pack owned"
        case .pending: "Waiting for approval"
        case .purchaseFailed: "Purchase didn’t finish"
        case .unverified: "Couldn’t verify"
        case .restoreFailed: "Couldn’t restore"
        case .nothingToRestore: "Nothing to restore"
        case .storeUnavailable: "Store unavailable"
        case .purchasesOff: "Purchases off"
        case .unlocked: "Icons unlocked"
        case .change: "Change icon"
        case .changeFailed: "Icon didn’t change"
        case .refunded: "Purchase refunded"
        case .inspector: "Icon inspector"
        }
    }
}

#if os(iOS)
/// What the App Store says in a preview. Keys on the recovery screens lead on to the state they would reach for real.
struct CeremonyLabIconScript {
    /// `.unlocked` starts with the icons owned.
    var status = StationIconStore.Status.idle
    var price: String? = "$2.99"
    var canMakePayments = true
    var check = StationIconStore.Status.idle
    var purchase = StationIconStore.Status.unlocked
    var restore = StationIconStore.Status.restored
}

extension CeremonyLabIconState {
    var script: CeremonyLabIconScript {
        switch self {
        case .packs, .buy, .inspector, .supporter, .partial: CeremonyLabIconScript()
        case .pending: CeremonyLabIconScript(status: .pending)
        case .purchaseFailed, .restoreFailed: CeremonyLabIconScript(status: .failed)
        case .unverified: CeremonyLabIconScript(status: .unverified, check: .unlocked)
        case .nothingToRestore: CeremonyLabIconScript(status: .nothingToRestore, restore: .nothingToRestore)
        case .storeUnavailable: CeremonyLabIconScript(status: .unavailable, price: nil, check: .unavailable)
        case .purchasesOff: CeremonyLabIconScript(canMakePayments: false, restore: .nothingToRestore)
        case .unlocked, .change, .changeFailed: CeremonyLabIconScript(status: .unlocked)
        case .refunded: CeremonyLabIconScript(status: .revoked)
        }
    }

    var stage: StationIconSheet.Stage {
        switch self {
        case .packs, .partial: .packs
        case .supporter: .packs
        case .pending: .recovery(.pending)
        case .purchaseFailed: .recovery(.purchaseFailed)
        case .unverified: .recovery(.unverified)
        case .restoreFailed: .recovery(.restoreFailed)
        case .nothingToRestore: .recovery(.nothingToRestore)
        case .storeUnavailable: .recovery(.unavailable)
        case .purchasesOff: .recovery(.purchasesOff)
        case .unlocked: .unlocked("\(StationIcon.collection.count - 1) new icons unlocked")
        case .buy, .change, .changeFailed, .refunded, .inspector: .browse
        }
    }
}

/// The app's own icon sheet on a scripted store, with Wake standing in as the Home Screen icon.
struct CeremonyLabIconReplay: View {
    private static let suite = "CeremonyLab"
    private static let defaults = UserDefaults(suiteName: suite)!

    private let state: CeremonyLabIconState
    @State private var store: StationIconStore
    @State private var icon: StationIcon
    @State private var active: String?
    @State private var dark = false

    init(_ state: CeremonyLabIconState, icon: StationIcon) {
        self.state = state
        _store = State(initialValue: StationIconStore(ceremonyLab: state.script, packs: state == .partial ? [.studio] : []))
        _icon = State(initialValue: icon)
    }

    /// The sheet remembers refunds and pending approvals, so each preview starts without the last one's.
    static func forgetLastRun() {
        defaults.removePersistentDomain(forName: suite)
    }

    var body: some View {
        if state == .inspector {
            StationIconInspector(preview: $icon, dark: $dark)
        } else {
            StationIconSheet(preview: icon, active: $active, store: store, stage: state.stage,
                             notice: state == .changeFailed ? .changeFailed : nil)
                .defaultAppStorage(Self.defaults)
                .environment(\.openURL, OpenURLAction { _ in .handled })
        }
    }
}
#endif
#endif
#endif
