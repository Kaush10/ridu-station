import StationCore
import StationDesignKit
import SwiftUI

struct AccountSignInSheet: View {
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var attempt: UUID?
    @State private var checks = 0
    @State private var checking = false
    @State private var misses = 0
    @State private var verifyPage: PublicWebPage?

    var body: some View {
        let flow = station.signIn
        StationModal(isDirty: flow.isSaving) {
            VStack(spacing: 0) {
                guidanceBanner
                ZStack(alignment: .bottom) {
                    if let attempt {
                        PublicWebView(page: station.signInPage, attempt: attempt, checks: checks,
                                      onLoaded: { station.advanceSignIn(.pageLoaded($0)) },
                                      onNavigating: { station.signInNavigationStarted(attempt: $0) },
                                      onNavigate: { station.signInNavigated(to: $1, attempt: $0) },
                                      onFailed: { station.advanceSignIn(.pageFailed($0, offline: $1)) },
                                      onCookies: { station.signInCookies($1, attempt: $0) },
                                      onChecked: { id, header in
                                          guard checking, id == self.attempt else { return }
                                          checking = false
                                          if station.signIn.canCheck, !station.checkSignIn(header, attempt: id) { misses += 1 }
                                      })
                        .id(attempt)
                    }
                    if let status = AccountSignInStatus(flow) {
                        AccountSignInCard(
                            status: status,
                            canVerify: station.signInVerifyPage() != nil,
                            retry: { reload() },
                            verify: { verifyPage = station.signInVerifyPage() },
                            choose: { station.advanceSignIn(.youChoose($0)) },
                            cancelChoosing: { station.advanceSignIn(.youCancelChoosing) }
                        )
                        .padding(EdgeInsets(top: 0, leading: PublicMetric.gutter, bottom: 24, trailing: PublicMetric.gutter))
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    }
                }
            }
            .animation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion), value: AccountSignInStatus(flow))
        } principal: {
            title
        } leading: {
            Button(role: .close) { close() }.disabled(flow.isSaving)
        } trailing: {
            Button("Reload", systemImage: "arrow.clockwise") { reload() }.disabled(!flow.canReload)
        } bottom: {
            if flow.canCheck {
                if checking {
                    PublicLoadingIndicator("Checking sign-in")
                } else {
                    Button(checkTitle(flow)) {
                        checking = true
                        checks += 1
                    }
                }
            }
        }
        .sheet(item: $verifyPage) { page in
            AccountVerifyPage(
                page: page,
                onCookies: {
                    station.mergeSignInVerifyCookies($0)
                    return true
                },
                done: {
                    if let retry = station.retrySignInAfterVerify() { attempt = retry }
                }
            )
        }
        .sensoryFeedback(PublicHaptics.warning, trigger: misses)
        .sensoryFeedback(trigger: flow) { old, now in
            switch (old, now) {
            case (.saving, .signedIn): PublicHaptics.success
            case (.saving, .failed): PublicHaptics.failure
            default: nil
            }
        }
        .onChange(of: flow) { _, now in
            if case .signedIn = now { dismiss() }
        }
        .task { if attempt == nil { attempt = station.openSignIn() } }
        .onDisappear { station.advanceSignIn(.youClose) }
    }

    private var guidanceBanner: some View {
        VStack(spacing: 0) {
            Text("HoYoverse email and password sign-in is most reliable. PlayStation accounts need an email linked in-game first.")
                .publicText(PublicTextStyle(12, color: PublicColor.detail))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, PublicMetric.gutter)
                .padding(.vertical, 8)
                .publicSurface(.well(radius: 0))
            StationHairline()
        }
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

    private func checkTitle(_ flow: PublicSignIn) -> String {
        if case .notSignedIn = flow { "Not signed in yet · Check again" } else { "I'm signed in" }
    }

    private func reload() {
        checking = false
        attempt = station.openSignIn()
    }

    private func close() {
        station.advanceSignIn(.youClose)
        dismiss()
    }
}

enum AccountSignInStatus: Hashable {
    case working(String)
    case choosing([GameRole])
    case captcha(title: String, detail: String)
    case failed(title: String, detail: String)

    init?(_ flow: PublicSignIn) {
        switch flow {
        case .reading: self = .working("Reading your Proxies…")
        case .choosing(_, _, let roles): self = .choosing(roles)
        case .saving: self = .working("Saving the session on this phone…")
        case .failed(let failure):
            switch failure {
            case .offline:
                self = .failed(title: "Can’t reach HoYoLAB", detail: "Turn off Airplane Mode or join Wi-Fi to reach HoYoLAB.")
            case .page:
                self = .failed(title: "HoYoLAB's page didn't load", detail: "Reload to try again.")
            case .roles(.captchaRequired):
                self = .captcha(title: "HoYoLAB wants a quick check",
                                detail: "Solve the verification puzzle on HoYoLAB, then continue signing in.")
            case .accountOnly:
                self = .failed(title: "HoYoLAB signed you in without game records",
                               detail: "Try again and sign in on this page once more.")
            case .noZZZRole:
                self = .failed(title: "No Zenless Zone Zero account",
                               detail: "This HoYoLAB login has no Proxy. Sign in with the account you play on.")
            case .roles(let error):
                self = .failed(title: "HoYoLAB didn't list your Proxies",
                               detail: error == .offline ? "Check your connection and try again." : "Try again in a moment.")
            case .keychain:
                self = .failed(title: "Couldn't save the session", detail: "Try signing in again.")
            case .archive:
                self = .failed(title: "Couldn't save the Proxy", detail: "Try signing in again.")
            }
        case .idle, .loading, .waiting, .notSignedIn, .signedIn:
            return nil
        }
    }
}

private struct AccountSignInCard: View {
    let status: AccountSignInStatus
    let canVerify: Bool
    let retry: () -> Void
    let verify: () -> Void
    let choose: (GameRole) -> Void
    let cancelChoosing: () -> Void

    var body: some View {
        PublicSlab {
            switch status {
            case .working(let text):
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small).tint(PublicColor.detail)
                    Text(text).publicText(PublicTextStyle(15, .medium))
                }
            case .choosing(let roles):
                VStack(alignment: .leading, spacing: 12) {
                    Text("Which Proxy?").publicText(PublicTextStyle(16, .semibold))
                    Text("This HoYoLAB login has more than one Zenless Zone Zero account. All of them stay on this phone.")
                        .publicText(PublicTextStyle(13.5, color: PublicColor.detail))
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: 8) {
                        ForEach(roles, id: \.uid) { role in
                            Button("\(role.nickname) · \(EventsFormat.uidLine(role.uid, region: role.region))") {
                                choose(role)
                            }
                            .buttonStyle(AccountKeyStyle(kind: .lit, size: .slab(48)))
                        }
                        Button("Cancel", action: cancelChoosing)
                            .buttonStyle(AccountKeyStyle(kind: .metal, size: .slab(46)))
                    }
                }
            case .captcha(let title, let detail):
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        AccountLamp(lamp: .amber, size: 8)
                        Text(title).publicText(PublicTextStyle(15, .semibold))
                    }
                    Text(detail).publicText(PublicTextStyle(14, color: PublicColor.detail))
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: 8) {
                        if canVerify {
                            Button("Verify on HoYoLAB", action: verify)
                                .buttonStyle(AccountKeyStyle(kind: .lit, size: .slab(48)))
                        }
                        Button("Try again", action: retry)
                            .buttonStyle(AccountKeyStyle(kind: canVerify ? .metal : .lit, size: .slab(48)))
                    }
                }
            case .failed(let title, let detail):
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        AccountLamp(lamp: .amber, size: 8)
                        Text(title).publicText(PublicTextStyle(15, .semibold))
                    }
                    Text(detail).publicText(PublicTextStyle(14, color: PublicColor.detail))
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Try again", action: retry).buttonStyle(AccountKeyStyle(kind: .lit, size: .slab(48)))
                }
            }
        }
        .accessibilityElement(children: .contain)
    }
}

struct AccountVerifyPage: View {
    let page: PublicWebPage
    var title: String = "Quick check"
    let onCookies: (String) -> Bool
    let done: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var attempt = UUID()
    @State private var checks = 0
    @State private var finishing = false
    @State private var loadFailed = false
    @State private var saveFailed = false

    var body: some View {
        StationModal(title, isDirty: finishing) {
            ZStack(alignment: .bottom) {
                PublicWebView(
                    page: page,
                    attempt: attempt,
                    checks: checks,
                    onLoaded: { _ in loadFailed = false },
                    onFailed: { _, _ in
                        finishing = false
                        loadFailed = true
                    },
                    onCookies: { _, header in _ = onCookies(header) },
                    onChecked: { _, header in
                        guard finishing else { return }
                        finishing = false
                        saveFailed = !onCookies(header)
                        if !saveFailed {
                            dismiss()
                            done()
                        }
                    }
                )
                .ignoresSafeArea(edges: .bottom)
                if loadFailed {
                    PublicSlab {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 8) {
                                AccountLamp(lamp: .amber, size: 8)
                                Text("HoYoLAB's page didn't load").publicText(PublicTextStyle(15, .semibold))
                            }
                            Text("Reload to try again.").publicText(PublicTextStyle(14, color: PublicColor.detail))
                            Button("Reload") {
                                loadFailed = false
                                attempt = UUID()
                            }
                            .buttonStyle(AccountKeyStyle(kind: .lit, size: .slab(48)))
                        }
                    }
                    .padding(EdgeInsets(top: 0, leading: PublicMetric.gutter, bottom: 24, trailing: PublicMetric.gutter))
                } else if saveFailed {
                    PublicSlab {
                        Text("Couldn't save the session. Tap Done to try again.")
                            .publicText(PublicTextStyle(14, color: PublicColor.detail))
                    }
                    .padding(EdgeInsets(top: 0, leading: PublicMetric.gutter, bottom: 24, trailing: PublicMetric.gutter))
                }
            }
        } leading: {
            Button(role: .close) { dismiss() }.disabled(finishing)
        } trailing: {
            if finishing {
                PublicLoadingIndicator("Checking session")
            } else {
                Button("Done", role: .confirm) {
                    #if os(iOS)
                    saveFailed = false
                    finishing = true
                    checks += 1
                    #else
                    dismiss()
                    done()
                    #endif
                }
                .disabled(loadFailed)
            }
        }
        .sensoryFeedback(PublicHaptics.failure, trigger: saveFailed) { _, failed in failed }
    }
}
