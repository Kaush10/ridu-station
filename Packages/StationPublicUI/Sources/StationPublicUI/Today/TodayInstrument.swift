import StationCore
import StationDesignKit
import SwiftUI

/// Paper `1CUN-1` medium, `1E3W-1` expanded.
struct TodayInstrument: View {
    let board: TodayBoard
    let history: Bool
    let openDay: String?
    let pick: (ActivityDay) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let battery = board.battery {
                TodayBattery(battery: battery)
                    .padding(EdgeInsets(top: 14, leading: 16, bottom: 0, trailing: 16))
                PublicBulbs(board.bulbs.map { PublicBulb(TodayFormat.name(of: $0.daily), lit: $0.isDone) })
                    .padding(EdgeInsets(top: 16, leading: 18, bottom: 0, trailing: 18))
                if let days = battery.interKnotPassDaysLeft {
                    HStack(spacing: 6) {
                        Image(systemName: "ticket").fixedPublicFont(.symbol(11)).foregroundStyle(PublicColor.muted)
                        Text("Inter-Knot Pass · \(days)d left").publicText(PublicTextStyle(12, tabular: true, color: PublicColor.muted))
                    }
                    .padding(EdgeInsets(top: 10, leading: 18, bottom: 0, trailing: 20))
                    .accessibilityElement(children: .combine)
                }
            } else {
                TodayDarkInstrument(connection: board.connection)
            }
            if let activity = board.activity {
                if history {
                    TodayHistory(activity: activity, openDay: openDay, pick: pick)
                        .padding(EdgeInsets(top: 18, leading: 16, bottom: 0, trailing: 16))
                } else {
                    ActivityGrid(months: TodayFormat.months(activity.weeks(18), style: .strip), style: .strip,
                                 selection: openDay, onPick: pick)
                        .padding(EdgeInsets(top: 14, leading: 16, bottom: 0, trailing: 16))
                }
            }
        }
    }
}

private struct TodayBattery: View {
    let battery: TodayBoard.Battery
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let format = TodayFormat()
        VStack(spacing: 10) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("BATTERY").publicText(PublicType.kicker)
                    PublicFigure("\(battery.isEstimate ? "≈" : "")\(battery.current)", unit: " of \(battery.max)",
                                 style: PublicType.figureHero, unitStyle: PublicType.unitLarge)
                        .animation(PublicMotion.unlessReduced(PublicMotion.number, reduceMotion), value: battery.current)
                        .padding(.bottom, Self.heroLineTail)
                }
                Spacer(minLength: 12)
                VStack(alignment: .trailing, spacing: 3) {
                    switch battery.state {
                    case .charging(let next, let full):
                        HStack(spacing: 7) {
                            TodayLiveDot(capped: false)
                            TodayChargeTicker(next: next)
                        }
                        Text("Full at \(format.time(full))").publicText(Self.caption)
                    case .capped(let since, let lost):
                        HStack(spacing: 7) {
                            TodayLiveDot(capped: true)
                            TodayCappedFor(since: since)
                        }
                        Text("\(lost) lost since \(format.time(since))").publicText(Self.caption)
                    }
                }
                .padding(.bottom, 6)
            }
            .padding(.horizontal, 4)
            CellMeter(value: battery.current, capacity: battery.max)
                .animation(PublicMotion.unlessReduced(PublicMotion.light, reduceMotion), value: battery.current)
        }
    }

    static let caption = PublicTextStyle(13, tabular: true, color: PublicColor.muted)
    /// Paper sets "182 of 240" as 44 and 15 px spans on one 48 px line; CSS grows that line box below the baseline
    /// for the small span, about 8 pt more than SwiftUI's.
    static let heroLineTail: CGFloat = 8
}

private struct TodayLiveDot: View {
    let capped: Bool

    var body: some View {
        Circle()
            .fill(capped ? PublicColor.down : PublicColor.lampGreen)
            .frame(width: 7, height: 7)
            .shadow(color: capped ? PublicColor.red.opacity(0.7) : PublicColor.up.opacity(0.7), radius: 3)
            .animation(PublicMotion.light, value: capped)
    }
}

private struct TodayChargeTicker: View {
    let next: Date
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let text = "+1 in \(TodayFormat.ticker(remaining))"
            Text(text)
                .publicText(PublicTextStyle(15, .semibold, tabular: true))
                .contentTransition(.numericText(countsDown: true))
                .animation(PublicMotion.unlessReduced(PublicMotion.number, reduceMotion), value: text)
        }
    }

    private var remaining: TimeInterval {
        let left = next.timeIntervalSince(station.now()), charge = Double(BatteryReading.secondsPerCharge)
        return left > 0 ? left : charge - (-left).truncatingRemainder(dividingBy: charge)
    }
}

private struct TodayCappedFor: View {
    let since: Date
    @Environment(PublicStation.self) private var station

    var body: some View {
        Text("Capped \(TodayFormat.cappedFor(station.inputs.now.timeIntervalSince(since)))")
            .publicText(PublicTextStyle(15, .semibold, tabular: true, color: PublicColor.down))
            .contentTransition(.numericText())
    }
}

private struct TodayDarkInstrument: View {
    let connection: TodayBoard.Connection

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("BATTERY").publicText(PublicType.kicker)
                    PublicFigure("–", style: PublicType.figureHero, color: PublicColor.faint)
                        .padding(.bottom, TodayBattery.heroLineTail)
                }
                .padding(.horizontal, 4)
                CellMeter(value: 0, capacity: 0)
            }
            .padding(EdgeInsets(top: 14, leading: 16, bottom: 0, trailing: 16))
            PublicBulbs(TodayBoard.Daily.allCases.map { PublicBulb(TodayFormat.name(of: $0), lit: false) })
                .padding(EdgeInsets(top: 16, leading: 18, bottom: 0, trailing: 18))
            Text(message)
                .publicText(PublicTextStyle(12, color: PublicColor.muted))
                .padding(EdgeInsets(top: 10, leading: 18, bottom: 0, trailing: 20))
        }
    }

    private var message: String {
        switch connection {
        case .noAccount: "Battery and dailies light up once you sign in."
        case .uidOnly: "A UID shows showcase agents. Sign in for battery and dailies."
        case .reading: "Reading HoYoLAB…"
        default: "Battery reads once HoYoLAB answers."
        }
    }
}

private struct TodayHistory: View {
    let activity: PublicActivity
    let openDay: String?
    let pick: (ActivityDay) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                stat("\(activity.streak)", unit: activity.streak == 1 ? " day" : " days", label: "STREAK")
                stat("\(activity.activeDays)", unit: " of \(activity.days)", label: "ACTIVE DAYS")
                stat("\(activity.milestones)", unit: nil, label: "MILESTONES")
            }
            .padding(.horizontal, 4)
            ActivityGrid(months: TodayFormat.months(activity.weeks(27), style: .calendar), style: .calendar,
                         selection: openDay, onPick: pick)
            ActivityLegend().padding(.horizontal, 4)
            if activity.isDayOne {
                Text("History starts today. Days before \(TodayFormat.monthDay(of: activity.today)) stay unobserved.")
                    .publicText(PublicTextStyle(12, color: PublicColor.muted))
                    .padding(.horizontal, 4)
            }
        }
    }

    private func stat(_ value: String, unit: String?, label: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            PublicFigure(value, unit: unit, style: PublicType.figureLarge, unitStyle: PublicType.unitSmall)
            Text(label).publicText(PublicType.kicker)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
