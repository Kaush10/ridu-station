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
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let check = CodeEntryCheck(entry, in: codes, inputs: inputs)
        let format = EventsFormat(region: codes.region)
        StationDrawer(.fitted) {
            StationDrawerHeader("Enter a code", subtitle: destination) {
                Button("Cancel") { dismiss() }.buttonStyle(.plain).frame(minHeight: 44)
            }
            HStack(spacing: 4) {
                TextField("Redemption code", text: $entry)
                    .focused($focused)
                    #if os(iOS)
                    .textInputAutocapitalization(.characters)
                    .keyboardType(.asciiCapable)
                    #endif
                    .autocorrectionDisabled()
                    // Return only puts the keyboard away. Redeem code is the one control that sends.
                    .submitLabel(.done)
                    .publicText(EventsStyle.code)
                    .padding(.vertical, 16)
                if entry.isEmpty { paste } else { clear }
            }
            .padding(.leading, 16)
            .padding(.trailing, 4)
            .frame(minHeight: 58)
            .publicSurface(.well(radius: PublicRadius.instrument))
            VisibleClock(.periodic(from: .now, by: 1), enabled: check.isWaiting) {
                Text(check.message(format, now: station.now()))
                    .publicText(PublicType.detail, color: check.needsAttention ? PublicColor.amber : PublicColor.detail)
                    .fixedSize(horizontal: false, vertical: true)
            }
            LitKey("Redeem code", fillsWidth: true) {
                if let candidate = check.candidate { send(candidate) }
            }.disabled(check.candidate == nil)
        }
        .onAppear { focused = true }
    }

    /// The system control hands over the clipboard only when tapped. It fills the field and never sends.
    private var paste: some View {
        PasteButton(payloadType: String.self) { @Sendable strings in
            guard let text = strings.first else { return }
            Task { @MainActor in entry = CodeEntryCheck.cleaned(text) }
        }
        .labelStyle(.titleOnly)
        .controlSize(.large)
        .buttonBorderShape(.capsule)
        .tint(PublicColor.machined)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .fixedSize()
    }

    private var clear: some View {
        Button {
            entry = ""
            focused = true
        } label: {
            Image(systemName: "xmark.circle.fill")
                .fixedPublicFont(.symbol(18))
                .symbolRenderingMode(.palette)
                .foregroundStyle(PublicColor.clearGlyph, PublicColor.muted)
                .frame(width: 44, height: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Clear code")
    }

    static func candidate(_ code: CodeRedemption.Code, in codes: EventsBoard.Codes, inputs: PublicInputs) -> EventsBoard.Code? {
        CodeEntryCheck(code, in: codes, inputs: inputs).candidate
    }
}

/// What the typed code means for the selected Proxy, from its saved answers, the catalog and this session. Only `ready`
/// can be sent.
enum CodeEntryCheck: Hashable {
    case incomplete
    case unsupportedCharacters
    case tooLong
    case redeemed(at: Date?)
    case alreadyUsed
    case expired(ended: Date?)
    case invalid
    case ineligible
    case signedOut
    /// Linked to HoYoLAB, but the saved session has no redeem token.
    case signInCannotRedeem
    case signInExpired
    case sending
    case waiting(until: Date)
    case ready(EventsBoard.Code)

    init(_ entry: String, in codes: EventsBoard.Codes, inputs: PublicInputs) {
        let text = Self.cleaned(entry)
        if let code = CodeRedemption.Code(rawValue: text) {
            self.init(code, in: codes, inputs: inputs)
        } else if !text.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) {
            self = .unsupportedCharacters
        } else {
            self = text.count < 4 ? .incomplete : .tooLong
        }
    }

    init(_ code: CodeRedemption.Code, in codes: EventsBoard.Codes, inputs: PublicInputs) {
        let redemption = inputs.redemption(of: code)
        let saved = inputs.uid.flatMap { uid in inputs.archive.claims.redemptions(of: uid).last { $0.code == code } }
        let ended = codes.expired.first { $0.code == code.rawValue }
        if let saved {
            self = switch saved.outcome {
            case .redeemed: .redeemed(at: saved.at)
            case .alreadyRedeemed: .alreadyUsed
            // HoYoLAB can end a code before its listed date, so only a date that has passed is worth showing.
            case .expired: .expired(ended: ended?.expires.flatMap { $0 <= inputs.now ? $0 : nil })
            case .invalid: .invalid
            case .ineligible: .ineligible
            }
        } else if case .redeemed(let at)? = codes.redeemed.first(where: { $0.code == code.rawValue })?.status {
            self = .redeemed(at: at)
        } else if let ended {
            self = .expired(ended: ended.expires)
        } else {
            switch redemption.phase {
            case .redeemed: self = .redeemed(at: nil)
            case .alreadyRedeemed: self = .alreadyUsed
            case .expired: self = .expired(ended: nil)
            case .invalid: self = .invalid
            case .ineligible: self = .ineligible
            case _ where !codes.canRedeem: self = inputs.account.isLinked ? .signInCannotRedeem : .signedOut
            case .unlinkedCopyOnly: self = inputs.account.isLinked ? .signInCannotRedeem : .signedOut
            case .sessionExpired: self = .signInExpired
            case .redeeming: self = .sending
            case .rateLimited(let until): self = .waiting(until: until)
            case .ready, .captchaRequired, .failed:
                self = .ready(codes.waiting.first { $0.code == code.rawValue }
                    ?? EventsBoard.Code(code: code.rawValue, rewards: [], expires: nil, status: .new(redemption)))
            }
        }
    }

    /// Chat apps and web pages add invisible marks around a code. Inner spaces stay, so a pasted sentence never joins up
    /// into something that looks like a code.
    static func cleaned(_ text: String) -> String {
        var scalars = text.unicodeScalars
        scalars.removeAll { $0.properties.generalCategory == .format }
        return String(scalars).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    var candidate: EventsBoard.Code? {
        if case .ready(let code) = self { code } else { nil }
    }

    var isWaiting: Bool {
        if case .waiting = self { true } else { false }
    }

    var needsAttention: Bool {
        switch self {
        case .incomplete, .sending: false
        case .ready(let code): EventsCodeLine.phase(of: code) != .ready
        default: true
        }
    }

    func message(_ format: EventsFormat, now: Date) -> String {
        switch self {
        case .incomplete: "4 to 32 letters and numbers."
        case .unsupportedCharacters: "Use only A to Z and 0 to 9, with no spaces or symbols."
        case .tooLong: "Too long. Codes have up to 32 letters and numbers."
        case .redeemed(let at):
            at.map { "Already redeemed for this Proxy on \(format.day($0))." } ?? "Already redeemed for this Proxy."
        case .alreadyUsed: "HoYoLAB says this UID already used this code."
        case .expired(let ended): ended.map { "This code ended \(format.day($0))." } ?? "HoYoLAB says this code has ended."
        case .invalid: "HoYoLAB doesn't know this code. Check it for typos."
        case .ineligible: "HoYoLAB says this UID can't use this code."
        case .signedOut: "Sign in to HoYoLAB to redeem codes."
        case .signInCannotRedeem: "This sign-in can't redeem codes. Sign in to HoYoLAB again."
        case .signInExpired: "Your sign-in expired. Sign in to HoYoLAB again."
        case .sending: "Sending this code to HoYoLAB."
        case .waiting(let until):
            "HoYoLAB asked for a moment. Try again in \(EventsFormat.seconds(until.timeIntervalSince(now)))."
        case .ready(let code): Self.readyMessage(code, format)
        }
    }

    private static func readyMessage(_ code: EventsBoard.Code, _ format: EventsFormat) -> String {
        switch EventsCodeLine.phase(of: code) {
        case .captchaRequired: return "HoYoLAB wanted a captcha last time. You can try again."
        case .failed(.offline): return "No connection last time. You can try again."
        case .failed(.maintenance): return "HoYoLAB was down for maintenance. You can try again."
        case .failed: return "This didn't go through last time. You can try again."
        default:
            guard !code.rewards.isEmpty else { return "HoYoLAB checks this code when you redeem." }
            let rewards = EventsFormat.rewards(code.rewards)
            return code.expires.map { "\(rewards) · ends \(format.weekdayDay($0))" } ?? rewards
        }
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
