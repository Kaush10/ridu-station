import StationCore
import StationDesignKit
import SwiftUI

struct AccountVerifySheet: View {
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var page: PublicWebPage?
    @State private var accountRevision: UUID?
    @State private var retrying = false
    /// Stays up while a retry runs, so the drawer keeps its copy, keys and height until HoYoLAB answers.
    @State private var failure: AccountVerifyFailure?
    /// Counts failures, since a retry can fail the same way twice.
    @State private var failures = 0
    @State private var signingIn = false
    /// The check this sheet is about. Reading again opens the gate, and an offline answer replaces the pause.
    @State private var challenge: HoYoLABError?

    var body: some View {
        let challenge = challenge ?? pausedChallenge
        let isPrivate = if case .chroniclePrivate = challenge { true } else { false }
        let action: AccountVerifyFailure.Action? = if let failure { failure.action } else { .verify }
        let phase: PublicKeyPhase = retrying ? .working : .ready
        StationDrawer(.fitted, dismissDisabled: retrying) {
            VStack(alignment: .leading, spacing: 18) {
                StationGlyphDisplay(systemName: isPrivate ? "lock.fill" : "checkmark.shield")
                    .frame(height: 104)
                VStack(spacing: 8) {
                    Text(isPrivate ? "Battle Chronicle is private" : "Verify your HoYoLAB account")
                        .publicText(PublicTextStyle(22, .bold, tracking: -0.01))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(failure?.reason ?? (isPrivate
                         ? "Turn on public game records in Battle Chronicle, then tap Done."
                         : "Complete HoYoLAB's check, then tap Done to resume."))
                        .publicText(PublicTextStyle(15, color: failure == nil ? PublicColor.figureDim : PublicColor.amber))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
                VStack(spacing: 10) {
                    switch action {
                    case .verify:
                        Button(isPrivate ? "Open Battle Chronicle" : "Verify on HoYoLAB") {
                            accountRevision = station.accountRevision
                            self.challenge = pausedChallenge ?? challenge
                            page = station.verifyPage()
                        }
                            .buttonStyle(AccountKeyStyle(kind: .lit, size: .slab(52), phase: phase))
                            // After a failure HoYoLAB has just answered, whatever the event feed says.
                            .disabled(retrying || (failure == nil && station.inputs.isOffline) || !station.inputs.account.isLinked)
                            .accessibilityValue(retrying ? "Refreshing HoYoLAB" : "")
                        if isPrivate {
                            Button("Open in Safari") {
                                guard !retrying else { return }
                                openURL(PublicWebPages.battleChronicleURL)
                            }
                                .buttonStyle(AccountKeyStyle(kind: .metal, size: .slab(52)))
                        }
                    case .signIn:
                        Button("Sign in again") { signingIn = true }
                            .buttonStyle(AccountKeyStyle(kind: .lit, size: .slab(52)))
                    case .retry:
                        Button("Try again") { retry() }
                            .buttonStyle(AccountKeyStyle(kind: .lit, size: .slab(52), phase: phase))
                            .disabled(retrying)
                            .accessibilityValue(retrying ? "Refreshing HoYoLAB" : "")
                    case nil:
                        EmptyView()
                    }
                    Button(action == nil ? "Close" : "Not now") {
                        guard !retrying else { return }
                        dismiss()
                    }
                        .buttonStyle(AccountKeyStyle(kind: .metal, size: .slab(52)))
                }
                // Disabling the metal keys would darken them for the length of a read.
                .allowsHitTesting(!retrying)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Battery and timers keep counting on this iPhone.")
                        .publicText(PublicTextStyle(13, color: PublicColor.muted))
                    if let code = failure == nil ? challenge?.pauseCode : failure?.code {
                        Text(verbatim: "HoYoLAB code \(code)").publicText(PublicTextStyle(12, tabular: true, color: PublicColor.verifyCode))
                    }
                }
            }
            .padding(.horizontal, 4)
        }
        .task { await station.openArchiveIfNeeded() }
        .sheet(item: $page) { page in
            AccountVerifyPage(
                page: page,
                title: isPrivate ? "Battle Chronicle" : "Verify HoYoLAB",
                onCookies: { header in
                    guard accountRevision == station.accountRevision else { return true }
                    guard station.mergeVerifyCookies(header) else { return false }
                    accountRevision = station.accountRevision
                    return true
                },
                done: retry
            )
        }
        .sheet(isPresented: $signingIn, onDismiss: {
            accountRevision = station.accountRevision
            finish(AccountVerifyFailure(station.inputs.gate))
        }) {
            AccountSignInSheet()
        }
        .sensoryFeedback(PublicHaptics.failure, trigger: failures)
    }

    private var pausedChallenge: HoYoLABError? {
        switch station.inputs.gate {
        case .paused(let error, _) where AccountVerifyFailure(station.inputs.gate)?.action == .verify: error
        default: nil
        }
    }

    private func retry() {
        guard !retrying else { return }
        retrying = true
        Task { finish(await AccountVerifyFailure.retrying(station, revision: accountRevision)) }
    }

    private func finish(_ outcome: AccountVerifyFailure?) {
        guard let outcome else { return dismiss() }
        // Closing sign-in without signing in leaves the same failure up, which isn't a new one.
        if retrying || outcome != failure { failures += 1 }
        retrying = false
        if outcome.action == .verify { challenge = pausedChallenge }
        failure = outcome
    }
}

/// Why reading didn't resume after a HoYoLAB check, and the one key that moves it on.
struct AccountVerifyFailure: Hashable, Sendable {
    enum Action: Hashable, Sendable {
        case verify, signIn, retry
    }

    let reason: String
    /// Nil when no key on this sheet helps, so it only closes.
    let action: Action?
    var code: Int?

    static let accountChanged = Self(reason: "This account changed before HoYoLAB answered.", action: nil)
    static let unfinished = Self(reason: "Couldn't refresh HoYoLAB. Try again.", action: .retry)

    /// Reads again for the account that opened the check. Nil only when HoYoLAB sent that account a new reading.
    static func retrying(_ station: PublicStation, revision: UUID?) async -> Self? {
        guard revision == station.accountRevision else { return .accountChanged }
        let started = station.now()
        await station.retryReads()
        guard revision == station.accountRevision else { return .accountChanged }
        if let failure = Self(station.inputs.gate) { return failure }
        // A cancelled read leaves the gate open without an answer.
        guard let readAt = station.inputs.today?.readAt, readAt >= started else { return .unfinished }
        return nil
    }
}

extension AccountVerifyFailure {
    init?(_ gate: HoYoLABReadGate) {
        switch gate {
        case .open:
            return nil
        case .paused(let error, _):
            switch error {
            case .captchaRequired:
                self.init(reason: "HoYoLAB still needs its check. Complete it, then tap Done.", action: .verify,
                          code: error.pauseCode)
            case .chroniclePrivate:
                self.init(reason: "Battle Chronicle is still private. Turn on public game records, then tap Done.",
                          action: .verify, code: error.pauseCode)
            case .sessionExpired:
                self.init(reason: "Your HoYoLAB session expired. Sign in again to resume.", action: .signIn,
                          code: error.pauseCode)
            default:
                self = .unfinished
            }
        case .retryLater(.offline, _):
            self.init(reason: "Can't reach HoYoLAB. Check your connection and try again.", action: .retry)
        case .retryLater(.maintenance, let at):
            self.init(reason: "HoYoLAB is under maintenance. Back about \(TodayFormat().time(at)).", action: nil)
        case .retryLater(.rateLimited, let at):
            self.init(reason: "HoYoLAB is busy. Try again after \(TodayFormat().time(at)).", action: nil)
        case .retryLater:
            self = .unfinished
        }
    }
}

private extension HoYoLABError {
    var pauseCode: Int? {
        switch self {
        case .sessionExpired(let code), .captchaRequired(let code), .chroniclePrivate(let code): code
        default: nil
        }
    }
}

extension PublicWebPage: Identifiable {
    public var id: Int { hashValue }
}
