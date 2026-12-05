import StationCore
import StationDesignKit
import SwiftUI

struct AccountVerifySheet: View {
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var page: PublicWebPage?

    var body: some View {
        let isPrivate = chroniclePrivateCode != nil
        PublicSheet(isPrivate ? "Battle Chronicle" : "Quick check") {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 8) {
                    AccountLamp(lamp: .amber, size: 8)
                    Text("HOYOLAB").publicText(PublicType.kicker)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(isPrivate ? "Battle Chronicle is private" : "HoYoLAB wants to check it's you")
                        .publicText(PublicTextStyle(22, .bold, tracking: -0.01))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(isPrivate
                         ? "Open Battle Chronicle on HoYoLAB, enable public game records in Settings, then tap Done."
                         : "Solve one puzzle on HoYoLAB's page. Reads resume right after.")
                        .publicText(PublicTextStyle(15, color: PublicColor.verifyDetail))
                        .fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: 10) {
                    Button(isPrivate ? "Open Battle Chronicle" : "Verify on HoYoLAB") { page = station.verifyPage() }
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
        }
        .sheet(item: $page) { page in
            AccountVerifyPage(
                page: page,
                title: isPrivate ? "Battle Chronicle" : "Quick check",
                onCookies: { station.mergeVerifyCookies($0) },
                done: {
                    Task {
                        await station.retryReads()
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

struct AccountVerifyPage: View {
    let page: PublicWebPage
    var title: String = "Quick check"
    let onCookies: (String) -> Void
    let done: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var attempt = UUID()
    @State private var checks = 0
    @State private var finishing = false
    @State private var loadFailed = false

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                PublicWebView(
                    page: page,
                    attempt: attempt,
                    checks: checks,
                    onLoaded: { _ in loadFailed = false },
                    onFailed: { _, _ in loadFailed = true },
                    onCookies: { _, header, _ in onCookies(header) },
                    onChecked: { _, header in
                        onCookies(header)
                        if finishing {
                            finishing = false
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
                }
            }
            .navigationTitle(title)
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", role: .confirm) {
                        #if os(iOS)
                        finishing = true
                        checks += 1
                        #else
                        dismiss()
                        done()
                        #endif
                    }
                    .disabled(finishing)
                }
            }
        }
        .presentationDetents([.large])
        .presentationBackground {
            PublicSurface(shape: .rounded(0), paints: [PublicSurface.sheetGround], shadows: []).equatable()
        }
        .preferredColorScheme(.dark)
    }
}
