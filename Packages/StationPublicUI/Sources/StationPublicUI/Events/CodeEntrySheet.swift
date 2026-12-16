import StationCore
import StationDesignKit
import SwiftUI

struct CodeEntrySheet: View {
    let codes: EventsBoard.Codes
    let inputs: PublicInputs
    let destination: String?
    let send: (EventsBoard.Code) -> Void
    @State private var entry = ""
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let code = CodeRedemption.Code(rawValue: entry)
        let candidate = code.flatMap { Self.candidate($0, in: codes, inputs: inputs) }
        StationDrawer(.fitted) {
            StationDrawerHeader("Enter a code", subtitle: destination) {
                Button("Cancel") { dismiss() }.buttonStyle(.plain).frame(minHeight: 44)
            }
            TextField("Redemption code", text: $entry)
                .focused($focused)
                #if os(iOS)
                .textInputAutocapitalization(.characters)
                .keyboardType(.asciiCapable)
                #endif
                .autocorrectionDisabled()
                .publicText(EventsStyle.code)
                .padding(16)
                .publicSurface(.well(radius: 14))
            if !entry.isEmpty, candidate == nil {
                Text(code == nil ? "Use 4 to 32 letters or numbers." : "This code is no longer available for this Proxy.")
                    .publicText(PublicType.detail, color: PublicColor.amber)
            } else if let candidate, !candidate.rewards.isEmpty {
                Text(EventsFormat.rewards(candidate.rewards)).publicText(PublicType.detail)
            }
            LitKey("Redeem code", fillsWidth: true) {
                if let candidate { send(candidate) }
            }.disabled(candidate == nil)
        }
        .onAppear { focused = true }
    }

    static func candidate(_ code: CodeRedemption.Code, in codes: EventsBoard.Codes, inputs: PublicInputs) -> EventsBoard.Code? {
        guard codes.canRedeem, inputs.redemption(of: code).canSend,
              !codes.redeemed.contains(where: { $0.code == code.rawValue }),
              !codes.expired.contains(where: { $0.code == code.rawValue }) else { return nil }
        if let uid = inputs.uid, inputs.archive.claims.redemptions(of: uid).contains(where: { $0.code == code }) {
            return nil
        }
        return codes.waiting.first { $0.code == code.rawValue }
            ?? EventsBoard.Code(code: code.rawValue, rewards: [], expires: nil, status: .new(inputs.redemption(of: code)))
    }
}

extension EventsBoard.Codes {
    func includingManualRetries(in inputs: PublicInputs) -> Self {
        guard canRedeem, !inputs.redemptions.isEmpty else { return self }
        let known = Set((new + redeemed + expired).map(\.code))
        let retries = inputs.redemptions.compactMap { code, redemption -> EventsBoard.Code? in
            guard !known.contains(code.rawValue) else { return nil }
            switch redemption.phase {
            case .failed, .rateLimited, .captchaRequired, .sessionExpired, .ready:
                return EventsBoard.Code(code: code.rawValue, rewards: [], expires: nil, status: .new(redemption))
            default:
                return nil
            }
        }.sorted { $0.code < $1.code }
        guard !retries.isEmpty else { return self }
        return Self(new: retries + new, redeemed: redeemed, expired: expired, newPolychromes: newPolychromes,
                    uid: uid, region: region, canRedeem: canRedeem)
    }
}
