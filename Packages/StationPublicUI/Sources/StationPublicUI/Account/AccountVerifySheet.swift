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

    var body: some View {
        let isPrivate = chroniclePrivateCode != nil
        StationDrawer(.fitted, dismissDisabled: retrying) {
            VStack(alignment: .leading, spacing: 18) {
                StationGlyphDisplay(systemName: isPrivate ? "lock.fill" : "checkmark.shield")
                    .frame(height: 104)
                VStack(spacing: 8) {
                    Text(isPrivate ? "Battle Chronicle is private" : "Verify your HoYoLAB account")
                        .publicText(PublicTextStyle(22, .bold, tracking: -0.01))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(isPrivate
                         ? "Turn on public game records in Battle Chronicle settings, then tap Done."
                         : "Complete the check on HoYoLAB, then tap Done to resume syncing.")
                        .publicText(PublicTextStyle(15, color: PublicColor.figureDim))
                        .fixedSize(horizontal: false, vertical: true)
                    if retrying {
                        PublicLoadingIndicator("Refreshing HoYoLAB")
                    }
                }
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
                VStack(spacing: 10) {
                    Button(isPrivate ? "Open Battle Chronicle" : "Verify on HoYoLAB") {
                        accountRevision = station.accountRevision
                        page = station.verifyPage()
                    }
                        .buttonStyle(AccountKeyStyle(kind: .lit, size: .slab(52)))
                        .disabled(station.inputs.isOffline || station.verifyPage() == nil)
                    if isPrivate {
                        Button("Open in Safari") { openURL(PublicWebPages.battleChronicleURL) }
                            .buttonStyle(AccountKeyStyle(kind: .metal, size: .slab(52)))
                    }
                    Button("Not now") { dismiss() }
                        .buttonStyle(AccountKeyStyle(kind: .metal, size: .slab(52)))
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Battery and timers keep counting on this iPhone.")
                        .publicText(PublicTextStyle(13, color: PublicColor.muted))
                    if let code = pauseCode {
                        Text(verbatim: "HoYoLAB code \(code)").publicText(PublicTextStyle(12, tabular: true, color: PublicColor.verifyCode))
                    }
                }
            }
            .padding(.horizontal, 4)
            .disabled(retrying)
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
                done: {
                    retrying = true
                    Task {
                        if accountRevision == station.accountRevision { await station.retryReads() }
                        dismiss()
                    }
                }
            )
        }
    }

    private var chroniclePrivateCode: Int? {
        if case .paused(.chroniclePrivate(let code), _) = station.inputs.gate { code } else { nil }
    }

    private var pauseCode: Int? {
        switch station.inputs.gate {
        case .paused(.captchaRequired(let code), _): code
        case .paused(.chroniclePrivate(let code), _): code
        default: nil
        }
    }
}

extension PublicWebPage: Identifiable {
    public var id: Int { hashValue }
}
