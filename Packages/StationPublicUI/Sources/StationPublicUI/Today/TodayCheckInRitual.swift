import StationCore
import StationDesignKit
import SwiftUI

nonisolated enum TodayCheckInRitualPhase: Equatable, Sendable {
    case sealed
    case signing
    case stamping
    case stamped

    static func initial(signedToday: Bool) -> TodayCheckInRitualPhase {
        signedToday ? .stamped : .sealed
    }

    func showsHalo(signedToday: Bool) -> Bool { self == .sealed && !signedToday }

    func onTapSign() -> TodayCheckInRitualPhase {
        self == .sealed ? .signing : self
    }

    func onSignedResult(succeeded: Bool) -> TodayCheckInRitualPhase {
        succeeded ? .stamping : .sealed
    }

    func onStampSettled() -> TodayCheckInRitualPhase {
        self == .stamping ? .stamped : self
    }
}

struct TodayCheckInWindow: Equatable {
    nonisolated struct Day: Identifiable, Equatable {
        enum State: Equatable {
            case complete
            case today(signed: Bool)
            case upcoming
        }

        let id: Int
        let state: State
        let reward: CheckIn.Reward?

        var isSigned: Bool { state == .complete || state == .today(signed: true) }
    }

    let days: [Day]
    let summaryLead: String
    let summaryTail: String
    let signedToday: Bool

    var summary: String { summaryLead + summaryTail }

    init(_ checkIn: CheckIn, in inputs: PublicInputs) {
        let date = inputs.clock.day(containing: inputs.now)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = inputs.region.timeZone
        calendar.locale = Locale(identifier: "en_US")
        let month = calendar.monthSymbols[date.month - 1]
        let total = max(0, checkIn.totalDays)
        let index = total - (checkIn.signedToday ? 1 : 0)
        let last = calendar.range(of: .day, in: .month, for: inputs.clock.start(of: date))?.count ?? 31
        let block = min(max(0, index), last - 1) / 7
        let first = block * 7
        days = (first..<min(first + 7, last)).map { slot in
            let state: Day.State
            if slot == index {
                state = .today(signed: checkIn.signedToday)
            } else {
                state = slot < total ? .complete : .upcoming
            }
            let reward = checkIn.rewards.indices.contains(slot) ? checkIn.rewards[slot] : nil
            return Day(id: slot + 1, state: state, reward: reward)
        }
        signedToday = checkIn.signedToday
        let possibleDays = date.day - (signedToday ? 0 : 1)
        summaryLead = total <= possibleDays ? "\(total) of \(date.day)" : "\(total)"
        summaryTail = " signed in \(month)"
    }
}

struct TodayCheckInRitual: View {
    let window: TodayCheckInWindow
    let inputs: PublicInputs
    let action: CheckInAction
    let onSign: () async -> Void
    let debugStage: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: TodayCheckInRitualPhase
    @State private var stampLanded = false
    @State private var tileFlipped: Bool
    @State private var yixuanPopped = false
    @State private var tapPulse = 0
    @State private var stampPulse = 0
    @State private var successPulse = 0
    @State private var ritualTask: Task<Void, Never>?
    @State private var viewportWidth: CGFloat?
    @State private var stripOverflows = false

    init(window: TodayCheckInWindow, inputs: PublicInputs, action: CheckInAction = .idle,
         debugStage: String? = nil, onSign: @escaping () async -> Void) {
        self.window = window
        self.inputs = inputs
        self.action = action
        self.debugStage = debugStage
        self.onSign = onSign
        let initial = TodayCheckInRitualPhase.initial(signedToday: window.signedToday)
        _phase = State(initialValue: initial)
        _tileFlipped = State(initialValue: window.signedToday)
    }

    var body: some View {
        let format = EventsFormat(region: inputs.region)
        let stampDate = format.dayCaps(inputs.now)
        VStack(alignment: .leading, spacing: 12) {
            strip(stampDate: stampDate)
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("HoYoLAB check-in").publicText(PublicType.rowTitleLarge)
                    summaryText
                    if case .failed = action, !window.signedToday {
                        Text("Check-in failed. Try again.").publicText(PublicType.detail, color: PublicColor.down)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                signControl
            }
            .padding(.leading, 4)
        }
        .padding(12)
        .publicSurface(.slab(shape: .continuous(28)))
        .overlay(alignment: .topTrailing) {
            if yixuanPopped {
                RiduStrollStickerView(role: .checkInStamped, size: 64,
                                      companion: inputs.companion, remoteArt: inputs.remoteArt)
                    .scaleEffect(yixuanPopped || reduceMotion ? 1 : 0.45)
                    .transition(.opacity)
                    .animation(reduceMotion ? PublicMotion.ceremonyReducedFade : PublicMotion.ceremonySticker,
                               value: yixuanPopped)
                    .offset(x: -6, y: -26)
            }
        }
        .sensoryFeedback(PublicHaptics.checkInTap, trigger: tapPulse)
        .sensoryFeedback(PublicHaptics.ceremonyStamp, trigger: stampPulse)
        .sensoryFeedback(PublicHaptics.success, trigger: successPulse)
        .onAppear {
            applyDebugStageIfNeeded()
        }
        .onDisappear {
            ritualTask?.cancel()
            ritualTask = nil
            if phase == .stamping {
                phase = phase.onStampSettled()
                tileFlipped = window.signedToday
            }
        }
        .onChange(of: window.signedToday) { old, new in
            if !old, new {
                if phase == .signing {
                    runStampSequence()
                } else {
                    phase = .stamped
                    tileFlipped = true
                }
            } else if old, !new {
                ritualTask?.cancel()
                phase = .sealed
                tileFlipped = false
                stampLanded = false
                yixuanPopped = false
            }
        }
        .onChange(of: action) { _, action in
            if case .failed = action, phase == .signing {
                phase = phase.onSignedResult(succeeded: false)
            }
        }
    }

    private var summaryText: some View {
        let lead = Text(window.summaryLead)
            .foregroundStyle(PublicColor.text)
            .fontWeight(.semibold)
        let tail = Text(window.summaryTail)
            .foregroundStyle(PublicColor.muted)
        return Text("\(lead)\(tail)")
            .publicText(PublicTextStyle(13, tabular: true, color: PublicColor.muted, maxScale: 1.3))
            .contentTransition(reduceMotion ? .identity : .numericText())
    }

    private func strip(stampDate: String) -> some View {
        ScrollView(.horizontal) {
            TodayCheckInStripLayout(viewportWidth: viewportWidth) {
                HStack(spacing: 5) {
                    ForEach(window.days) { day in
                        let isToday = if case .today = day.state { true } else { false }
                        let stamping = isToday && phase == .stamping
                        TodayCheckInTile(
                            day: day,
                            signedFace: day.isSigned && (!isToday || tileFlipped),
                            stamping: stamping,
                            stampLanded: stamping && stampLanded,
                            stampDate: stampDate,
                            showHalo: isToday && phase.showsHalo(signedToday: window.signedToday)
                        )
                        .equatable()
                    }
                }
                .padding(TodayCheckInStripLayout.padding)
            }
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .scrollClipDisabled(!stripOverflows)
        .scrollDisabled(!stripOverflows)
        .pausesOLEDChromaWhileScrolling()
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { viewportWidth = $0 }
        .onScrollGeometryChange(for: Bool.self) { $0.contentSize.width > $0.containerSize.width } action: { _, overflows in
            stripOverflows = overflows
        }
        .frame(maxWidth: TodayCheckInStripLayout.maximumViewportWidth(days: window.days, tileFlipped: tileFlipped))
        .publicSurface(.well(radius: 16))
    }

    @ViewBuilder private var signControl: some View {
        if window.signedToday && tileFlipped {
            HStack(spacing: 5) {
                Image(systemName: "checkmark").foregroundStyle(PublicColor.up)
                Text("Signed").publicText(PublicType.keyLabel)
            }
            .transition(.opacity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Signed in today")
        } else {
            LitKey("Sign") {
                tapPulse += 1
                phase = phase.onTapSign()
                Task { await onSign() }
            }
            .disabled(action == .signing || phase == .stamping)
            .accessibilityHint("Stamps today’s check-in")
        }
    }

    private func runStampSequence() {
        ritualTask?.cancel()
        phase = phase.onSignedResult(succeeded: true)
        stampLanded = false
        tileFlipped = false
        yixuanPopped = false
        withAnimation(reduceMotion ? PublicMotion.ceremonyReducedFade : PublicMotion.ceremonyStamp) {
            stampLanded = true
        }
        ritualTask = Task {
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            stampPulse += 1
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? PublicMotion.ceremonyReducedFade : PublicMotion.light) {
                tileFlipped = true
                phase = phase.onStampSettled()
            }
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            successPulse += 1
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? PublicMotion.ceremonyReducedFade : PublicMotion.ceremonySticker) {
                yixuanPopped = true
            }
        }
    }

    private func applyDebugStageIfNeeded() {
        #if DEBUG
        switch debugStage {
        case "stamping":
            phase = .stamping
            stampLanded = true
            tileFlipped = false
            yixuanPopped = false
        case "stamped":
            phase = .stamped
            stampLanded = true
            tileFlipped = true
            yixuanPopped = true
        default:
            break
        }
        #endif
    }
}

struct TodayCheckInStripLayout: Layout {
    static let padding: CGFloat = 6
    let viewportWidth: CGFloat?

    static func maximumViewportWidth(days: [TodayCheckInWindow.Day], tileFlipped: Bool) -> CGFloat? {
        guard days.count == 1, let day = days.first, case .today = day.state, !day.isSigned || !tileFlipped else {
            return nil
        }
        return TodayCheckInTile.unsignedWidth + 2 * padding
    }

    static func rowProposal(idealWidth: CGFloat, viewportWidth: CGFloat?) -> ProposedViewSize {
        guard let viewportWidth, idealWidth <= viewportWidth else { return .unspecified }
        return ProposedViewSize(width: viewportWidth, height: nil)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let row = subviews.first else { return .zero }
        let ideal = row.sizeThatFits(.unspecified)
        let fit = Self.rowProposal(idealWidth: ideal.width, viewportWidth: viewportWidth)
        // The tiles have a fixed height. Subpixel rounding inside the row must not enable scrolling when it fits.
        return CGSize(width: fit.width ?? ideal.width, height: ideal.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let fit = Self.rowProposal(idealWidth: bounds.width, viewportWidth: viewportWidth)
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: fit)
    }
}

private struct TodayCheckInTile: View, Equatable {
    nonisolated static let unsignedWidth: CGFloat = 60
    let day: TodayCheckInWindow.Day
    let signedFace: Bool
    let stamping: Bool
    let stampLanded: Bool
    let stampDate: String
    let showHalo: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.day == rhs.day && lhs.signedFace == rhs.signedFace && lhs.stamping == rhs.stamping
            && lhs.stampLanded == rhs.stampLanded && lhs.stampDate == rhs.stampDate && lhs.showHalo == rhs.showHalo
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("\(day.id)")
                .publicText(PublicTextStyle(11, isToday ? .bold : .semibold, tabular: true, color: dayNumberColor, maxScale: 1.2))
            Spacer(minLength: 2)
            badge
            Spacer(minLength: 0)
            footer
        }
        .padding(.top, 9)
        .padding(.bottom, isToday && !signedFace ? 9 : 12)
        .frame(width: isToday && !signedFace ? Self.unsignedWidth : nil)
        .frame(minWidth: isToday && !signedFace ? Self.unsignedWidth : 34,
               maxWidth: isToday && !signedFace ? Self.unsignedWidth : .infinity)
        .frame(height: 84)
        .overlay(alignment: .bottom) {
            if showRankAccent {
                Rectangle()
                    .fill(PublicColor.checkInRankAccent)
                    .frame(height: 3)
                    .background { Self.rankShadow.equatable() }
            }
        }
        .clipShape(.rect(cornerRadius: 10))
        .publicSurface(tileSurface)
        .background {
            if showHalo && !reduceMotion {
                CheckInHalo()
            }
        }
        .overlay {
            if stamping {
                stampOverlay
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isToday ? "Day \(day.id), today" : "Day \(day.id)")
        .accessibilityValue(accessibilityValue)
    }

    private var stampOverlay: some View {
        let scale: CGFloat = stampLanded || reduceMotion ? 1.0 : 1.35
        let angle: Double = stampLanded || reduceMotion ? -8 : -20
        return ZStack {
            if !reduceMotion && stampLanded {
                impactRays
            }
            Circle()
                .fill(PublicColor.ground.opacity(0.68))
                .frame(width: 54, height: 54)
            Circle()
                .strokeBorder(PublicColor.up, lineWidth: 2.4)
                .frame(width: 54, height: 54)
            Circle()
                .strokeBorder(PublicColor.up.opacity(0.75), lineWidth: 1.2)
                .frame(width: 44, height: 44)
            VStack(spacing: 0) {
                Text("HOYOLAB")
                    .publicText(PublicTextStyle(6, .bold, tracking: 0.12, color: PublicColor.up, maxScale: 1))
                Text("SIGNED")
                    .publicText(PublicTextStyle(11, .heavy, expanded: true, tracking: 0.02, color: PublicColor.up, maxScale: 1))
                Text(stampDate)
                    .publicText(PublicTextStyle(6, .bold, tracking: 0.12, color: PublicColor.up, maxScale: 1))
            }
        }
        .opacity(stampLanded ? 0.95 : 0)
        .scaleEffect(scale)
        .rotationEffect(.degrees(angle))
        .allowsHitTesting(false)
    }

    private var impactRays: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let angles: [Double] = [-38, 12, 148]
            for deg in angles {
                let rad = deg * .pi / 180
                var ray = Path()
                ray.move(to: CGPoint(x: center.x + cos(rad) * 30, y: center.y + sin(rad) * 30))
                ray.addLine(to: CGPoint(x: center.x + cos(rad) * 36, y: center.y + sin(rad) * 36))
                context.stroke(ray, with: .color(EventsStyle.stampGreenInner),
                               style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            }
        }
        .frame(width: 74, height: 74)
    }

    @ViewBuilder private var badge: some View {
        if signedFace {
            Circle()
                .fill(PublicColor.lampGreen)
                .frame(width: 22, height: 22)
                .overlay {
                    Image(systemName: "checkmark")
                        .fixedPublicFont(.symbol(10.5, .bold))
                        .foregroundStyle(PublicColor.checkInCheckInk)
                }
                .background { Self.checkShadow.equatable() }
        } else if let reward = day.reward {
            if isToday && isPolychrome {
                OLEDChromaSeal(.checkInReward(amount: reward.count))
            } else if isPolychrome {
                PolychromeGlyph().frame(width: 24, height: 24)
            } else {
                Image(systemName: symbol(for: reward))
                    .fixedPublicFont(.symbol(18, .semibold))
                    .foregroundStyle(PublicColor.figureDim)
                    .frame(height: 26)
            }
        } else {
            Image(systemName: "minus")
                .fixedPublicFont(.symbol(12))
                .foregroundStyle(PublicColor.muted)
        }
    }

    @ViewBuilder private var footer: some View {
        if signedFace {
            Color.clear.frame(height: 13)
        } else if isToday && isPolychrome {
            EmptyView()
        } else if let reward = day.reward {
            Text(reward.count >= 1_000 ? TodayFormat.number(reward.count) : "×\(reward.count)")
                .publicText(PublicTextStyle(11, .semibold, tabular: true, color: PublicColor.figureDim, maxScale: 1.15))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .padding(.horizontal, 2)
        } else {
            Color.clear.frame(height: 13)
        }
    }

    private var dayNumberColor: Color {
        if isToday && !signedFace { return PublicColor.text }
        if signedFace { return PublicColor.checkInDayMuted }
        return PublicColor.detail
    }

    private var tileSurface: PublicSurface {
        if isToday && !signedFace { return Self.todaySurface }
        if signedFace { return Self.completedSurface }
        return Self.upcomingSurface
    }

    private var showRankAccent: Bool {
        guard !signedFace, !isToday, let name = day.reward?.name else { return false }
        return name == "W-Engine Power Supply" || name == "Senior Investigator Log"
    }

    private var isToday: Bool {
        if case .today = day.state { true } else { false }
    }

    private var isPolychrome: Bool { day.reward?.name.caseInsensitiveCompare("Polychrome") == .orderedSame }

    private var accessibilityValue: String {
        if signedFace { return "Signed" }
        if let reward = day.reward { return "\(reward.count) \(reward.name)" }
        return "Reward unavailable"
    }

    private func symbol(for reward: CheckIn.Reward) -> String {
        if isPolychrome { return "diamond.fill" }
        switch reward.name {
        case "Dennies": return "centsign.circle"
        case "Official Investigator Log", "Senior Investigator Log": return "book.closed.fill"
        case "W-Engine Power Supply": return "bolt.batteryblock.fill"
        default: return "gift.fill"
        }
    }

    private static let completedSurface = PublicSurface(
        shape: .rounded(10),
        paints: [.vertical([(0x23252AFF, 0), (0x1B1D20FF, 1)])],
        shadows: [.inset(0, 1, 0, 0, 0xFFFFFF14), .outer(0, 0, 0, 1, 0x000000FF)]
    )

    private static let checkShadow = PublicSurface(
        shape: .capsule, paints: [], shadows: [.outer(0, 0, 8, 0, PublicColor.up.opacity(0.35))]
    )

    private static let rankShadow = PublicSurface(
        shape: .rounded(0), paints: [], shadows: [.outer(0, 0, 8, 0, PublicColor.checkInRankAccent.opacity(0.5))]
    )

    private static let todaySurface = PublicSurface(
        shape: .rounded(10),
        paints: [.vertical([(0x3E4147FF, 0), (0x2C2E33FF, 0.55), (0x24262AFF, 1)])],
        shadows: [.inset(0, 1, 0, 0, 0xFFFFFF47), .inset(0, 0, 0, 1, 0xFFFFFF14), .outer(0, 0, 0, 1, 0x000000FF),
                  .outer(0, 0, 16, 0, 0xFFFFFF14), .outer(0, 8, 14, -6, 0x000000E6)]
    )

    private static let upcomingSurface = PublicSurface(
        shape: .rounded(10),
        paints: [.vertical([(0x2E3035FF, 0), (0x23252AFF, 1)])],
        shadows: [.inset(0, 1, 0, 0, 0xFFFFFF24), .inset(0, 0, 0, 1, 0xFFFFFF0F), .outer(0, 0, 0, 1, 0x000000FF)]
    )
}
