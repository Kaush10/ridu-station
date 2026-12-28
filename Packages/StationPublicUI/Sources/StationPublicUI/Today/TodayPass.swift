import CoreGraphics
import Foundation
import StationCore
import StationDesignKit

/// A day's ticket art with the ticket it shows, so art still up while the next day's loads keeps its own framing.
nonisolated struct TodayPassArt: Sendable {
    let image: CGImage
    let ticket: InterKnotTicketCatalog.Ticket

    /// What the deck shows once the day's load returns. With nothing loaded, the art already up stays through the
    /// month it prints.
    static func settled(_ loaded: Self?, over shown: Self?, on day: GameDay) -> Self? {
        loaded ?? (shown?.ticket.month == day.month ? shown : nil)
    }
}

nonisolated extension TodayPassArt {
    init?(_ cutout: InterKnotPassCutout) {
        let size = cutout.ticket.imageSize
        guard let image = PublicImageCache.downsample(cutout.png, maxPixelSize: Int(max(size.width, size.height))) else {
            return nil
        }
        self.init(image: image, ticket: cutout.ticket)
    }
}

/// The active Inter-Knot Pass as the deck draws it. Nil without an active pass, which keeps the deck in battery mode.
struct TodayPass: Equatable {
    /// How a strip bar or calendar tile looks. Missed and unobserved days share the slot.
    enum Look: Equatable {
        case claimed, todayClaimed, todayWaiting, toCome, slot, outside
    }

    let projection: InterKnotPassProjection
    let daysLeft: Int
    let nextReset: Date

    init?(in inputs: PublicInputs) {
        guard inputs.account.isLinked, let uid = inputs.uid, let snapshot = inputs.today,
              let projection = inputs.archive.interKnotPassProjection(for: uid, at: inputs.now),
              let daysLeft = snapshot.interKnotPass.daysLeft(at: inputs.now) else { return nil }
        self.projection = projection
        self.daysLeft = daysLeft
        nextReset = inputs.clock.nextDailyReset(after: inputs.now)
    }

    /// The last game day the pass pays out, queued passes included.
    var endsOn: GameDay { projection.lastBlockDay.adding(days: projection.queuedDays) }

    /// The pill's yellow lead and white tail. The last day reads LAST DAY, not 0 DAYS LEFT: it still pays out.
    var daysLeftLead: String { daysLeft == 0 ? "LAST" : "\(daysLeft)" }
    var daysLeftUnit: String { daysLeft == 0 ? " DAY" : daysLeft == 1 ? " DAY LEFT" : " DAYS LEFT" }
    var daysLeftSpoken: String { daysLeft == 0 ? "last day" : "\(daysLeft)\(daysLeftUnit.lowercased())" }
    var endsStamp: String { TodayFormat.stamp(of: endsOn) }

    #if DEBUG || TESTFLIGHT
    /// Ceremony Lab's on-screen-only Polychromes, added to TOTAL COLLECTED for screen recordings.
    static let showcaseKey = "TodayShowcasePolychromes"
    var showcaseExtra = 0
    /// The stem of Ceremony Lab's picked ticket. Empty leaves Today on its own daily turn.
    static let labTicketKey = "TodayPassTicketOverride"
    #endif

    private var shownTotal: Int {
        #if DEBUG || TESTFLIGHT
        projection.totalCollectedPolychromes + showcaseExtra
        #else
        projection.totalCollectedPolychromes
        #endif
    }

    var hero: String { TodayFormat.number(shownTotal) }

    /// TOTAL COLLECTED at rest. A tap on the figure or label swaps in the first day the app saw this account.
    func heroLabel(showsSince: Bool) -> String {
        guard showsSince, let first = projection.firstObservedDay else { return "TOTAL COLLECTED" }
        return "SINCE \(TodayFormat.monthDay(of: first).uppercased())"
    }
    var worth: String {
        let pulls = shownTotal / PullWallet.polychromesPerPull
        return "\(pulls) \(pulls == 1 ? "pull" : "pulls")"
    }
    var claimedPercent: String { projection.claimedPercent.map { "\($0)%" } ?? "—" }
    var claimedCaption: String { "claimed · \(projection.lifetimeCounts.missed) missed" }

    var blockSum: String { TodayFormat.number(projection.blockCollectedPolychromes) }
    var blockTotal: String { "\(InterKnotPassProjection.polychromesPerBlock)" }
    var blockTrailing: String {
        if projection.queuedDays > 0 { return "+\(projection.queuedDays) DAYS QUEUED" }
        let first = TodayFormat.monthDay(of: projection.firstBlockDay).uppercased()
        return "\(first) – \(TodayFormat.monthDay(of: projection.lastBlockDay).uppercased())"
    }

    var toCome: String { TodayFormat.number(projection.polychromesToCome) }
    var toComeCaption: String {
        "to come · \(projection.polychromesToCome / TodaySnapshot.InterKnotPass.dailyPolychromes) × "
            + "\(TodaySnapshot.InterKnotPass.dailyPolychromes)"
    }

    /// Q2: today's +90 still unclaimed. An unverified claim shows today waiting without the clock.
    var showsWaitingClock: Bool { projection.showsWaitingClock }

    func look(_ day: InterKnotPassProjection.Day) -> Look {
        switch day.state {
        case .claimed: day.day == projection.today ? .todayClaimed : .claimed
        case .waiting: .todayWaiting
        case .toCome: .toCome
        case .missed, .unobserved: .slot
        case .outside: .outside
        }
    }
}

extension TodayAccountCards {
    /// The deck's mode: battery whenever no pass is active, whatever was last chosen.
    func mode(_ chosen: PublicHeadTodayStatus.Mode) -> PublicHeadTodayStatus.Mode {
        pass == nil ? .battery : chosen
    }
}

/// The tab tug: a rubber band per tab that arms the switch at `armDistance` of finger travel.
nonisolated enum TodayPassTug {
    static let spec = TodayPassSnapSpec()

    /// The pass stub follows the finger at `stubRubber` and tops out at `stubStretch`. The battery tab is notably
    /// stiffer: it gives less from the first point and tops out much sooner.
    static let stubRubber: CGFloat = 0.38
    static let stubStretch: CGFloat = 10
    static let batteryRubber: CGFloat = 0.15
    static let batteryStretch: CGFloat = 3.5

    /// `battery` is the battery tab, pulled in pass mode; otherwise the pass stub, pulled in battery mode.
    static func offset(forPull pull: CGFloat, battery: Bool = false) -> CGFloat {
        guard pull > 0 else { return 0 }
        let rubber = battery ? batteryRubber : stubRubber, stretch = battery ? batteryStretch : stubStretch
        return (1 - 1 / (pull * rubber / stretch + 1)) * stretch
    }

    static func isArmed(pull: CGFloat) -> Bool {
        pull >= CGFloat(spec.armDistance)
    }

    /// Only a downward pull starts the tug, so upward swipes keep scrolling the page.
    static func acceptsPull(_ translation: CGSize) -> Bool {
        translation.height > abs(translation.width)
    }

    /// How far below its rest the ticket starts when it shoots up out of the stub tab.
    static func ticketRise(fromTug tug: CGFloat) -> CGFloat {
        CGFloat(spec.ticketTravelBase) + tug
    }
}
