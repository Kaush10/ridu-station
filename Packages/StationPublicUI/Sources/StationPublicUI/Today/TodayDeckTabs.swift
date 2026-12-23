import StationCore
import StationDesignKit
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// The owner stays on screen while the two tabs trade places. Count crossings so a quick
/// release in the same update cannot erase the arm feedback.
@Observable final class DeckTabFeedback {
    @ObservationIgnored private var armed = false
    private(set) var arms = 0
    private(set) var tucks = 0

    func track(_ distance: CGFloat) {
        let reached = TodayPassTug.isArmed(pull: distance)
        if reached && !armed { arms += 1 }
        armed = reached
    }

    func reset() { armed = false }

    func tuck() {
        reset()
        tucks += 1
    }
}

struct DeckTabHaptics: ViewModifier {
    let feedback: DeckTabFeedback
    var battery = true

    func body(content: Content) -> some View {
        content
            .environment(feedback)
            .sensoryFeedback(trigger: feedback.arms) { _, _ in
                battery ? PublicHaptics.batteryArm : PublicHaptics.selection
            }
            .sensoryFeedback(PublicHaptics.passTuck, trigger: feedback.tucks)
    }
}

/// The day's ticket, scaled so its body spans `bodyWidth` and placed so the body's top-left corner sits at the frame's
/// left edge, `bodyY` down. The art around the body overhangs freely.
struct TodayTicketArt: View {
    let art: TodayPassArt
    let bodyWidth: CGFloat
    let bodyY: CGFloat

    var body: some View {
        let ticket = art.ticket
        let scale = bodyWidth / ticket.bodyRect.width
        Image(decorative: art.image, scale: 1)
            .resizable()
            .interpolation(.high)
            .frame(width: ticket.imageSize.width * scale, height: ticket.imageSize.height * scale)
            .offset(x: -ticket.bodyRect.minX * scale, y: bodyY - ticket.bodyRect.minY * scale)
            .id(ticket.stem)
            .transition(.opacity)
            .accessibilityHidden(true)
    }
}

/// INTER-KNOT · ENDS over the end date, as printed on the ticket's stub. Without art the date is set in text ink.
struct TodayPassStubPrint: View {
    let endsStamp: String
    var onPaper = true

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("INTER-KNOT · ENDS")
                .fixedPublicFont(.text(9, .bold))
                .tracking(9 * 0.18)
                .foregroundStyle(PublicColor.passStubMuted)
                .frame(height: 11)
            Text(endsStamp)
                .fixedPublicFont(.text(17, .heavy, expanded: true))
                .tracking(17 * 0.01)
                .foregroundStyle(onPaper ? PublicColor.passStubInk : PublicColor.text)
                .frame(height: 20)
        }
        .lineLimit(1)
        .fixedSize()
    }
}

/// The ticket in the pass screen: art fit to the 334 pt aperture with its overhang left free, the days-left pill and
/// the stub's end date printed where the ticket carries them.
struct TodayPassTicket: View {
    let pass: TodayPass
    let art: TodayPassArt?
    /// Where the stub print sits. The tab under the deck prints it lower on its strip, so a ticket drawn out of the tab
    /// starts its print there and slides it home.
    var printY: CGFloat = Self.printY
    @Environment(\.stationTypography) private var typography

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let art {
                TodayTicketArt(art: art, bodyWidth: Self.fitWidth, bodyY: Self.bodyInset)
            }
            daysLeft
                .frame(height: 23)
                .offset(x: 37, y: 13)
            TodayPassStubPrint(endsStamp: pass.endsStamp, onPaper: art != nil)
                .offset(x: 19, y: printY)
        }
        .frame(width: Self.fitWidth, height: CGFloat(TodayPassTug.spec.aperturePassHeight), alignment: .topLeading)
        .accessibilityHidden(true)
    }

    private var daysLeft: some View {
        let count = Text(pass.daysLeftLead)
            .font(typography.font(.text(14, .heavy, expanded: true, tabular: true)))
            .tracking(14 * 0.06)
            .foregroundStyle(PublicColor.passYellow)
        let unit = Text(pass.daysLeftUnit)
            .font(typography.font(.text(12, .heavy, expanded: true, tabular: true)))
            .tracking(12 * 0.06)
            .foregroundStyle(PublicColor.text)
        return Text("\(count)\(unit)").lineLimit(1).fixedSize()
    }

    static let fitWidth = CGFloat(TodayPassTug.spec.fitWidthPt)
    static let bodyHeight = fitWidth * InterKnotTicketCatalog.Geometry.bodySize.height
        / InterKnotTicketCatalog.Geometry.bodySize.width
    static let height = CGFloat(TodayPassTug.spec.aperturePassHeight)
    static let printY: CGFloat = 137
    static let bodyInset = CGFloat(TodayPassTug.spec.bodyInsetPt)
}

/// D18: the frameless ticket stub hanging under the deck in battery mode. Static paper and art, no seal, no claim.
struct TodayPassStubTab: View {
    let pass: TodayPass
    let art: TodayPassArt?

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let art {
                TodayTicketArt(art: art, bodyWidth: TodayDeckTab.width, bodyY: Self.bodyY)
            }
            TodayPassStubPrint(endsStamp: pass.endsStamp)
                .offset(x: 20, y: Self.printY)
        }
        .frame(width: TodayDeckTab.width, height: Self.clipHeight, alignment: .topLeading)
        .clipped()
        .frame(height: TodayDeckTab.height, alignment: .top)
        .background(PublicColor.ticketStubPaper)
        .clipShape(.rect(bottomLeadingRadius: 16, bottomTrailingRadius: 16))
        .overlay(alignment: .bottom) { TodayTabGrip() }
        .publicSurface(Self.drop)
    }

    /// The art stops 6.3 pt above the paper's foot.
    static let clipHeight = TodayDeckTab.height - 6.3
    private static let bodyY = clipHeight
        + (TodayPassTicket.bodyInset - TodayPassTicket.bodyHeight) * TodayDeckTab.width / TodayPassTicket.fitWidth
    static let printY: CGFloat = 25
    private static let drop = PublicSurface(shape: .corners(0, 0, 16, 16), paints: [],
                                            shadows: [.outer(0, 10, 18, -10, 0x000000B3)])
}

/// D21: the dark battery tab under the deck in pass mode, in A1 ink without glow.
struct TodayBatteryTab: View {
    let battery: TodayBroadcastBattery?
    var shown = true
    @Environment(PublicStation.self) private var station

    var body: some View {
        face
            .padding(.horizontal, 10)
            .frame(width: TodayDeckTab.width, height: TodayDeckTab.height, alignment: .top)
            .clipShape(.rect(bottomLeadingRadius: 16, bottomTrailingRadius: 16))
            .publicSurface(.batteryTabFrame)
            .overlay(alignment: .bottom) { TodayTabGrip() }
    }

    private var face: some View {
        HStack(spacing: 8) {
            if let battery {
                let tone = battery.instrument.reading.state.lampTone
                HStack(spacing: 8) {
                    TodayBatteryGlyph(ink: tone.ink.opacity(PublicInkLevel.lit))
                        .frame(width: 19, height: 30)
                    VStack(alignment: .leading, spacing: 4) {
                        TodayLCDText("BATTERY", size: 10, tracking: 0.14, ink: tone.ink.opacity(PublicInkLevel.label))
                            .frame(height: 12)
                        HStack(spacing: 0) {
                            TodayLCDText(battery.instrument.quantity, size: 12, tracking: 0.04, ink: tone.ink)
                            TodayLCDText("/\(BatteryChamberReading.capacity)", size: 12, tracking: 0.04,
                                         ink: tone.ink.opacity(PublicInkLevel.lit))
                        }
                        .frame(height: 14)
                    }
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 4) {
                    HStack(spacing: 3) {
                        ForEach(BatteryChamberReading.ceilings, id: \.self) { ceiling in
                            TodayBatteryChamber(fill: battery.instrument.reading.fill(upTo: ceiling), tone: tone, size: .tab)
                        }
                    }
                    .frame(height: 12)
                    fact(battery, tone: tone)
                        .frame(height: 14)
                }
            } else {
                TodayBatteryGlyph(ink: PublicColor.muted)
                    .frame(width: 19, height: 30)
                Text("BATTERY")
                    .fixedPublicFont(.lcd(10, .medium))
                    .tracking(10 * 0.14)
                    .foregroundStyle(PublicColor.muted)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 54)
        .padding(.top, 20)
        .publicSurface(.batteryTabFace)
    }

    /// FULL 8:51 PM, FULL IN 2H 12M, BACKUP +24 EST., or FULL 52H · +173 EST.
    @ViewBuilder private func fact(_ battery: TodayBroadcastBattery, tone: PublicLampTone) -> some View {
        let label = tone.ink.opacity(PublicInkLevel.label)
        HStack(spacing: 6) {
            switch battery.instrument.battery.state {
            case .charging(_, let full):
                if battery.instrument.reading.state == .amber {
                    TodayLCDText("FULL IN", size: 10, tracking: 0.14, ink: label)
                    VisibleClock(.everyMinute, enabled: shown) {
                        TodayLCDText(TodayFormat.span(full.timeIntervalSince(station.now())).uppercased(), size: 12,
                                     weight: .regular, tracking: 0.04, ink: tone.ink)
                    }
                } else {
                    TodayLCDText("FULL", size: 10, tracking: 0.14, ink: label)
                    TodayLCDText(TodayFormat().time(full), size: 12, weight: .regular, tracking: 0.04, ink: tone.ink)
                }
            case .capped:
                let backup = battery.instrument.reading.backup
                if battery.instrument.reading.state == .crimson, let backup {
                    TodayLCDText("FULL", size: 10, tracking: 0.14, ink: label)
                    let hours = Int(backup.secondsSinceFull / 3600)
                    let dot = Text("·").foregroundStyle(label)
                    Text("\(hours)H \(dot) +\(TodayFormat.number(backup.gainedSinceCap))")
                        .fixedPublicFont(.lcd(12))
                        .tracking(12 * 0.04)
                        .foregroundStyle(tone.ink)
                        .lineLimit(1)
                        .fixedSize()
                } else {
                    TodayLCDText("BACKUP", size: 10, tracking: 0.14, ink: label)
                    TodayLCDText(backup.map { "+\(TodayFormat.number($0.gainedSinceCap))" } ?? "—", size: 12,
                                 weight: .regular, tracking: 0.04, ink: tone.ink)
                }
                if backup != nil {
                    TodayEstimateChip(ink: tone.ink)
                }
            }
        }
    }
}

/// Both tabs: 346 × 84, tucked 20 under the deck so 64 shows.
nonisolated enum TodayDeckTab {
    static let width: CGFloat = 346
    static let height: CGFloat = 84
    static let tuck: CGFloat = 20
    static var band: CGFloat { height - tuck }
}

/// The 32 × 3 grip, 3.5 pt up from a tab's foot.
struct TodayTabGrip: View {
    var body: some View {
        Capsule()
            .fill(PublicColor.tabGrip.opacity(0.5))
            .frame(width: 32, height: 3)
            .padding(.bottom, 3.5)
            .accessibilityHidden(true)
    }
}

/// Where a tab takes touches: the band below the deck, not the part tucked under it.
nonisolated struct TodayDeckTabBand: Shape {
    func path(in rect: CGRect) -> Path {
        Path(rect.divided(atDistance: TodayDeckTab.tuck, from: .minYEdge).remainder)
    }
}

#if os(iOS)
/// A one-finger downward pull on a tab. Upward and sideways swipes fail at once so the page keeps scrolling.
struct TodayTabTug: UIGestureRecognizerRepresentable {
    let changed: (CGFloat) -> Void
    let ended: (CGFloat) -> Void
    let cancelled: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Relay { Relay() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Relay.act(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        updateUIGestureRecognizer(pan, context: context)
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) {
        context.coordinator.changed = changed
        context.coordinator.ended = ended
        context.coordinator.cancelled = cancelled
    }

    final class Relay: NSObject, UIGestureRecognizerDelegate {
        var changed: (CGFloat) -> Void = { _ in }
        var ended: (CGFloat) -> Void = { _ in }
        var cancelled: () -> Void = {}
        /// The spec arms at 36 pt of finger travel from touch-down. UIKit restarts the pan's translation at zero once
        /// it recognizes, so the travel before that is carried here.
        private var lead: CGFloat = 0

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let translation = pan.translation(in: nil)
            let direction = translation == .zero ? pan.velocity(in: nil) : translation
            lead = translation.y
            return TodayPassTug.acceptsPull(CGSize(width: direction.x, height: direction.y))
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other === (other.view as? UIScrollView)?.panGestureRecognizer
        }

        @objc func act(_ pan: UIPanGestureRecognizer) {
            let dy = lead + pan.translation(in: nil).y
            switch pan.state {
            case .began, .changed: changed(dy)
            case .ended: ended(dy)
            case .cancelled, .failed: cancelled()
            default: break
            }
        }
    }
}
#endif
