import StationCore
import StationDesignKit
import SwiftUI

extension CodexRead {
    var loading: Bool { phase == .idle || phase == .loading }
    var failed: Bool { phase == .failed(retryable: true) }
}

private struct ReadKey<Resource: Equatable>: Equatable {
    let resource: Resource
    let offline: Bool
}

extension View {
    /// Keep request identity and failure feedback local to the presented resource.
    func codexRead<Resource: Equatable>(_ read: Binding<CodexRead>, resource: Resource, offline: Bool,
                                       load: @escaping @MainActor () async -> Bool) -> some View {
        let request = read.wrappedValue.request
        return self
            .onChange(of: ReadKey(resource: resource, offline: offline), initial: true) { _, _ in
                read.wrappedValue.reset()
                read.wrappedValue.start()
            }
            .task(id: request) {
                guard let request, read.wrappedValue.request == request else { return }
                let success = await load()
                guard !Task.isCancelled else { return }
                withAnimation(PublicMotion.headFade) { read.wrappedValue.finish(request, success: success) }
            }
            .sensoryFeedback(PublicHaptics.failure, trigger: read.wrappedValue.failureFeedback)
    }
}

struct CodexStatusRow: View {
    let subject: String
    var loading = false
    let offline: Bool
    let retry: () -> Void

    var body: some View {
        Group {
            if loading {
                CodexLoadingStatus(subject: subject)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        message.fixedSize()
                        Spacer(minLength: 0)
                        key
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        message
                        key
                    }
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
        .background(PublicColor.lcdGlass, in: .rect(cornerRadius: PublicRadius.drawerTile))
        .transition(.opacity)
    }

    private var message: some View {
        let title = subject.prefix(1).uppercased() + subject.dropFirst()
        return Text(offline ? "Offline · no saved \(subject)" : "\(title) unavailable")
            .publicText(PublicTextStyle(13, color: PublicColor.detail))
    }

    private var key: some View {
        Button("Retry", action: retry).buttonStyle(.publicKey(.metal, compact: true, chromePress: true)).fixedSize()
            .accessibilityLabel("Retry loading \(subject)")
    }
}

struct CodexLoadingStatus: View {
    let subject: String
    var body: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text("Loading \(subject)...").publicText(PublicTextStyle(13, color: PublicColor.detail))
        }
        .padding(.horizontal, 4)
    }
}

struct CodexSavedStatus: View {
    let offline: Bool
    let date: Date?
    let region: ServerRegion
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if offline {
                CodexOfflinePill(reference: date.flatMap { CodexReference.saved($0).drawerText(in: region.timeZone) })
                    .transition(.opacity)
            }
        }
        .animation(PublicMotion.reducedToFade(PublicMotion.land, reduceMotion), value: offline)
    }
}

extension CompanionDetail {
    var savedAt: Date? {
        if case .ready(_, let date) = self { date } else { nil }
    }

    var offline: Bool {
        if case .unavailable(let offline) = self { offline } else { false }
    }
}
