import StationCore
import StationDesignKit
import SwiftUI

struct AccountSignInSheet: View {
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // A role retry gets a new request ID, but must not load another login page behind the verification sheet.
    @State private var loginAttempt: UUID?
    @State private var checks = 0
    @State private var checking = false
    @State private var misses = 0
    @State private var verification: Verification?

    private struct Verification: Identifiable {
        let id = UUID()
        let attempt: UUID
        let page: PublicWebPage
    }

    var body: some View {
        let flow = station.signIn
        let retryAttempt = station.cookieGate.retryAttempt
        StationModal(isDirty: flow.isSaving) {
            VStack(spacing: 0) {
                guidanceBanner
                ZStack(alignment: .bottom) {
                    if let attempt = loginAttempt {
                        PublicWebView(page: station.signInPage, attempt: attempt, checks: checks,
                                      onLoaded: { station.advanceSignIn(.pageLoaded($0)) },
                                      onNavigating: { station.signInNavigationStarted(attempt: $0) },
                                      onNavigate: { station.signInNavigated(to: $1, attempt: $0) },
                                      onFailed: { station.advanceSignIn(.pageFailed($0, offline: $1)) },
                                      onCookies: { station.signInCookies($1, attempt: $0) },
                                      onChecked: { id, header in
                                          guard checking, id == loginAttempt else { return }
                                          checking = false
                                          if station.signIn.canCheck, !station.checkSignIn(header, attempt: id) { misses += 1 }
                                      })
                        .id(attempt)
                        .allowsHitTesting(flow.canCheck || flow == .loading(attempt))
                    }
                    if let status = AccountSignInStatus(flow) {
                        AccountSignInCard(
                            status: status,
                            canVerify: station.signInVerifyPage() != nil,
                            retry: {
                                guard station.signIn == flow else { return }
                                if let retryAttempt {
                                    station.retrySignInRoleRead(attempt: retryAttempt)
                                } else {
                                    reload()
                                }
                            },
                            verify: {
                                guard let retryAttempt, let page = station.signInVerifyPage() else { return }
                                verification = Verification(attempt: retryAttempt, page: page)
                            },
                            choose: { if station.signIn == flow { station.advanceSignIn(.youChoose($0)) } },
                            cancelChoosing: {
                                guard station.signIn == flow else { return }
                                checking = false
                                station.advanceSignIn(.youCancelChoosing)
                                loginAttempt = flow.attempt
                            }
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
        .sheet(item: $verification) { challenge in
            AccountVerifyPage(
                page: challenge.page,
                onCookies: {
                    guard verification?.id == challenge.id else { return false }
                    station.mergeSignInVerifyCookies($0, attempt: challenge.attempt)
                    return true
                },
                done: {
                    station.retrySignInAfterVerify(attempt: challenge.attempt)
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
        .task { if loginAttempt == nil { reload() } }
        .onDisappear { if verification == nil { station.advanceSignIn(.youClose) } }
    }

    private var guidanceBanner: some View {
        VStack(spacing: 0) {
            let guidance = if case .notSignedIn = station.signIn {
                "Try your HoYoverse email. On PlayStation, link an email in the game first."
            } else {
                "HoYoLAB checks your password. Your session stays in this iPhone’s Keychain."
            }
            Text(guidance)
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
        guard station.signIn.canReload else { return }
        checking = false
        loginAttempt = station.openSignIn()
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
        case .saving: self = .working("Saving session on this iPhone…")
        case .failed(let failure):
            switch failure {
            case .offline:
                self = .failed(title: "Can't reach HoYoLAB", detail: "Check your internet connection and try again.")
            case .page:
                self = .failed(title: "HoYoLAB didn't load", detail: "Try again to reload the sign-in page.")
            case .roles(.captchaRequired):
                self = .captcha(title: "HoYoLAB needs verification",
                                detail: "Complete the check on HoYoLAB, then tap Done to finish signing in.")
            case .accountOnly:
                self = .failed(title: "Sign-in didn't finish",
                               detail: "HoYoLAB didn't include Battle Chronicle access, so try signing in again.")
            case .noZZZRole:
                self = .failed(title: "No Zenless Zone Zero account",
                               detail: "Sign in with the HoYoLAB account that has your Proxy.")
            case .roles(.sessionExpired):
                self = .failed(title: "Sign-in session expired",
                               detail: "Try again to sign in on HoYoLAB.")
            case .roles(let error):
                self = .failed(title: "Couldn't load your Proxies",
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
                    Text("Choose a Proxy").publicText(PublicTextStyle(16, .semibold))
                    Text("Pick the Proxy to open first, and switch between them anytime in Account.")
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
    var title: String = "Verify HoYoLAB"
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
                    onLoaded: { id in if id == attempt { loadFailed = false } },
                    onFailed: { id, _ in
                        guard id == attempt else { return }
                        finishing = false
                        loadFailed = true
                    },
                    onCookies: { id, header in
                        guard id == attempt, !loadFailed else { return }
                        _ = onCookies(header)
                    },
                    onChecked: { id, header in
                        guard id == attempt, finishing else { return }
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
                                Text("HoYoLAB didn't load").publicText(PublicTextStyle(15, .semibold))
                            }
                            Text("Reload to try again.").publicText(PublicTextStyle(14, color: PublicColor.detail))
                            Button("Reload") {
                                loadFailed = false
                                saveFailed = false
                                attempt = UUID()
                            }
                            .buttonStyle(AccountKeyStyle(kind: .lit, size: .slab(48)))
                        }
                    }
                    .padding(EdgeInsets(top: 0, leading: PublicMetric.gutter, bottom: 24, trailing: PublicMetric.gutter))
                } else if saveFailed {
                    PublicSlab {
                        Text("Couldn't save the updated session, so tap Done to try again.")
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
