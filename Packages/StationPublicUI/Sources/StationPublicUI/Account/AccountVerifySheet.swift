import StationCore
import StationDesignKit
import SwiftUI

/// Paper `1JRG-1`.
struct AccountVerifySheet: View {
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss
    @State private var page: PublicWebPage?

    var body: some View {
        PublicSheet("Quick check") {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 8) {
                    AccountLamp(lamp: .amber, size: 8)
                    Text("HOYOLAB").publicText(PublicType.kicker)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("HoYoLAB wants to check it's you")
                        .publicText(PublicTextStyle(22, .bold, tracking: -0.01))
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Solve one puzzle on HoYoLAB's page. Reads resume right after.")
                        .publicText(PublicTextStyle(15, color: PublicColor.verifyDetail))
                        .fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: 10) {
                    Button("Verify on HoYoLAB") { page = station.verifyPage() }
                        .buttonStyle(AccountKeyStyle(kind: .lit, size: .slab(52)))
                        .disabled(station.inputs.isOffline)
                    Button("Not now") { dismiss() }
                        .buttonStyle(AccountKeyStyle(kind: .metal, size: .slab(52)))
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Battery and timers keep counting on this phone in the meantime.")
                        .publicText(PublicTextStyle(13, color: PublicColor.muted))
                    if let code = verifyCode {
                        Text(verbatim: "HoYoLAB code \(code)").publicText(PublicTextStyle(12, tabular: true, color: PublicColor.verifyCode))
                    }
                }
            }
            .padding(.horizontal, 4)
        }
        .sheet(item: $page) { page in
            AccountVerifyPage(page: page) {
                Task {
                    await station.retryReads()
                    dismiss()
                }
            }
        }
    }

    private var verifyCode: Int? {
        if case .paused(.captchaRequired(let code), _) = station.inputs.gate { code } else { nil }
    }
}

extension PublicWebPage: Identifiable {
    public var id: Int { hashValue }
}

private struct AccountVerifyPage: View {
    let page: PublicWebPage
    let done: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var attempt = UUID()

    var body: some View {
        NavigationStack {
            PublicWebView(page: page, attempt: attempt)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle("Quick check")
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done", role: .confirm) {
                            dismiss()
                            done()
                        }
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
