import StationCore
import StationDesignKit
import SwiftUI

/// Paper `1IRI-1`.
struct AccountSignInSheet: View {
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var attempt: UUID?
    @State private var checks = 0
    @State private var misses = 0

    var body: some View {
        let flow = station.signIn
        NavigationStack {
            ZStack(alignment: .bottom) {
                if let attempt {
                    PublicWebView(page: station.signInPage, attempt: attempt, checks: checks,
                                  onLoaded: { station.advanceSignIn(.pageLoaded($0)) },
                                  onFailed: { station.advanceSignIn(.pageFailed($0, offline: $1)) },
                                  onCookies: { station.signInCookies($1, attempt: $0) },
                                  onChecked: { if !station.checkSignIn($1, attempt: $0) { misses += 1 } })
                }
                if let status = AccountSignInStatus(flow) {
                    AccountSignInCard(status: status) { reload() }
                        .padding(EdgeInsets(top: 0, leading: PublicMetric.gutter, bottom: 24, trailing: PublicMetric.gutter))
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion), value: AccountSignInStatus(flow))
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { close() }.disabled(flow.isSaving)
                }
                ToolbarItem(placement: .principal) { title }
                ToolbarItem(placement: .primaryAction) {
                    Button("Reload", systemImage: "arrow.clockwise") { reload() }.disabled(!flow.canReload)
                }
                #if os(iOS)
                if flow.canCheck {
                    ToolbarItem(placement: .bottomBar) {
                        Button(checkTitle(flow)) { checks += 1 }
                    }
                }
                #endif
            }
        }
        .interactiveDismissDisabled(flow.isSaving)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground {
            PublicSurface(shape: .rounded(0), paints: [PublicSurface.sheetGround], shadows: []).equatable()
        }
        .preferredColorScheme(.dark)
        .confirmationDialog("Which Proxy?", isPresented: choosing, titleVisibility: .visible) {
            if case .choosing(_, _, let roles) = flow {
                ForEach(roles, id: \.uid) { role in
                    Button("\(role.nickname) · \(EventsFormat.uidLine(role.uid, region: role.region))") {
                        station.advanceSignIn(.youChoose(role))
                    }
                }
            }
        } message: {
            Text("This HoYoLAB login has more than one Zenless Zone Zero account. All of them stay on this phone.")
        }
        .sensoryFeedback(PublicHaptics.warning, trigger: misses)
        .sensoryFeedback(PublicHaptics.success, trigger: flow) { _, now in
            if case .signedIn = now { true } else { false }
        }
        .onChange(of: flow) { _, now in
            if case .signedIn = now { dismiss() }
        }
        .task { if attempt == nil { attempt = station.openSignIn() } }
        .onDisappear { station.advanceSignIn(.youClose) }
    }

    private var title: some View {
        VStack(spacing: 1) {
            HStack(spacing: 4) {
                Image(systemName: "lock.fill").fixedPublicFont(.symbol(11, .semibold)).foregroundStyle(PublicColor.muted)
                Text("Sign in").publicText(PublicType.sheetTitle)
            }
            Text(station.signInPage.host).publicText(PublicTextStyle(11.5, color: PublicColor.muted, maxScale: 1.2))
        }
        .accessibilityElement(children: .combine)
    }

    private var choosing: Binding<Bool> {
        Binding(get: { if case .choosing = station.signIn { true } else { false } }, set: { _ in })
    }

    private func checkTitle(_ flow: PublicSignIn) -> String {
        if case .notSignedIn = flow { "Not signed in yet · Check again" } else { "I'm signed in" }
    }

    private func reload() {
        attempt = station.openSignIn()
    }

    private func close() {
        station.advanceSignIn(.youClose)
        dismiss()
    }
}

enum AccountSignInStatus: Hashable {
    case working(String)
    case failed(title: String, detail: String)

    init?(_ flow: PublicSignIn) {
        switch flow {
        case .reading: self = .working("Reading your Proxies…")
        case .choosing: self = .working("Choose a Proxy")
        case .saving: self = .working("Saving the session on this phone…")
        case .failed(let failure):
            switch failure {
            case .offline:
                self = .failed(title: "You're offline", detail: "Turn off Airplane Mode or join Wi-Fi to reach HoYoLAB.")
            case .page:
                self = .failed(title: "HoYoLAB's page didn't load", detail: "Reload to try again.")
            case .roles(.captchaRequired):
                self = .failed(title: "HoYoLAB wants a quick check", detail: "Wait a few minutes, then try again.")
            case .accountOnly:
                self = .failed(title: "HoYoLAB signed you in without game records",
                               detail: "Try again and sign in on this page once more.")
            case .noZZZRole:
                self = .failed(title: "No Zenless Zone Zero account",
                               detail: "This HoYoLAB login has no Proxy. Sign in with the account you play on.")
            case .roles(let error):
                self = .failed(title: "HoYoLAB didn't list your Proxies",
                               detail: error == .offline ? "You're offline." : "Try again in a moment.")
            case .keychain:
                self = .failed(title: "Couldn't save the session", detail: "Nothing was kept. Try again.")
            }
        case .idle, .loading, .waiting, .notSignedIn, .signedIn:
            return nil
        }
    }
}

private struct AccountSignInCard: View {
    let status: AccountSignInStatus
    let retry: () -> Void

    var body: some View {
        PublicSlab {
            switch status {
            case .working(let text):
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small).tint(PublicColor.detail)
                    Text(text).publicText(PublicTextStyle(15, .medium))
                }
            case .failed(let title, let detail):
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        AccountLamp(lamp: .amber, size: 8)
                        Text(title).publicText(PublicTextStyle(15, .semibold))
                    }
                    Text(detail).publicText(PublicTextStyle(14, color: PublicColor.detail))
                    Button("Try again", action: retry).buttonStyle(AccountKeyStyle(kind: .lit, size: .slab(48)))
                }
            }
        }
        .accessibilityElement(children: .contain)
    }
}
