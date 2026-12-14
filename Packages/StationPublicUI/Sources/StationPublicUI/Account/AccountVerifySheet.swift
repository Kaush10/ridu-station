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
                HStack(spacing: 8) {
                    if retrying {
                        PublicLoadingIndicator("Refreshing HoYoLAB")
                    } else {
                        AccountLamp(lamp: .amber, size: 8)
                    }
                    Text("HOYOLAB").publicText(PublicType.kicker)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(isPrivate ? "Battle Chronicle is private" : "HoYoLAB wants to check it's you")
                        .publicText(PublicTextStyle(22, .bold, tracking: -0.01))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(isPrivate
                         ? "Open Battle Chronicle on HoYoLAB, enable public game records in Settings, then tap Done."
                         : "Solve one puzzle on HoYoLAB's page. Reads resume right after.")
                        .publicText(PublicTextStyle(15, color: PublicColor.verifyDetail))
                        .fixedSize(horizontal: false, vertical: true)
                }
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
                    Text("Battery and timers keep counting on this phone in the meantime.")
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
                title: isPrivate ? "Battle Chronicle" : "Quick check",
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
