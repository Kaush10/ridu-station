import StationCore
import StationDesignKit
import SwiftUI

struct TodayInstrument: View {
    let board: TodayBoard
    let history: Bool
    let openDay: String?
    let pick: (ActivityDay) -> Void
    @Environment(PublicStation.self) private var station

    var body: some View {
        let inputs = station.inputs
        let snapshot = inputs.account.isLinked ? inputs.today : nil
        let instrument = board.battery.flatMap { battery in
            snapshot.map { TodayBatteryInstrument(battery, source: $0.battery, now: inputs.now) }
        }
        let format = TodayFormat()
        let drawer = drawer(instrument, pass: snapshot.flatMap { TodayFormat.memberCard($0, in: inputs) })
        if history {
            drawer
        } else {
            drawer.publicHeadBatteryStatus(format.batteryHead(instrument, in: inputs))
        }
    }

    private func drawer(_ instrument: TodayBatteryInstrument?, pass: (days: String, claim: String?)?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let instrument {
                TodayBattery(instrument: instrument)
                    .padding(EdgeInsets(top: 14, leading: 16, bottom: 0, trailing: 16))
                PublicBulbs(board.bulbs.map { PublicBulb(TodayFormat.name(of: $0.daily), lit: $0.isDone) })
                    .padding(EdgeInsets(top: 16, leading: 18, bottom: 0, trailing: 18))
                if let pass {
                    HStack(spacing: 6) {
                        Image(systemName: "ticket")
                            .fixedPublicFont(.symbol(11))
                            .foregroundStyle(PublicColor.detail)
                        Text("Inter-Knot Pass")
                            .publicText(PublicTextStyle(12, .semibold, color: PublicColor.text, maxScale: 1.2))
                        Text("· \(pass.days)")
                            .publicText(PublicTextStyle(12, tabular: true, color: PublicColor.muted, maxScale: 1.2))
                        if let claim = pass.claim {
                            Spacer(minLength: 4)
                            let claimed = claim == "Claimed today"
                            HStack(spacing: 4) {
                                Image(systemName: claimed ? "checkmark.circle.fill" : "circle.dashed")
                                    .fixedPublicFont(.symbol(11, .semibold))
                                    .foregroundStyle(claimed ? PublicColor.up : PublicColor.passAmber)
                                Text(claim)
                                    .publicText(PublicTextStyle(12, tabular: true, color: PublicColor.detail, maxScale: 1.2))
                            }
                        }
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
    let instrument: TodayBatteryInstrument
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let reading = instrument.reading
        VStack(spacing: 10) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        BatteryChamberGlyph(reading.state, ink: PublicColor.text)
                        Text("BATTERY").publicText(PublicType.kicker)
                    }
                    HStack(alignment: .center, spacing: 8) {
                        PublicFigure(instrument.quantity, style: PublicType.figureHero)
                            .animation(PublicMotion.unlessReduced(PublicMotion.number, reduceMotion), value: reading.value)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(reading.runsReady) \(reading.runsReady == 1 ? "run" : "runs") ready")
                                .publicText(PublicTextStyle(13, .semibold, tabular: true, maxScale: 1.25))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                            Text("of \(BatteryChamberReading.capacity)")
                                .publicText(PublicTextStyle(13, color: PublicColor.muted, maxScale: 1.25))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                Spacer(minLength: 12)
                VStack(alignment: .trailing, spacing: 3) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(reading.state.ink)
                            .frame(width: 6, height: 6)
                            .accessibilityHidden(true)
                        switch instrument.battery.state {
                        case .charging(let next, let full):
                            if reading.state == .amber {
                                TodayNearCapTicker(full: full)
                            } else {
                                TodayChargeTicker(next: next, full: full)
                            }
                        case .capped:
                            Text(TodayFormat.cappedDuration(instrument))
                                .publicText(PublicTextStyle(15, .semibold, tabular: true, maxScale: 1.25))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .contentTransition(.numericText())
                        }
                    }
                    if case .charging(_, let full) = instrument.battery.state {
                        Text(reading.state == .amber ? TodayFormat().time(full) : "Full at \(TodayFormat().time(full))")
                            .publicText(PublicTextStyle(13, color: PublicColor.muted, maxScale: 1.25))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        if reading.state == .amber {
                            Text("then 3× slower")
                                .publicText(PublicTextStyle(11, color: PublicColor.muted, maxScale: 1.2))
                                .lineLimit(1)
                        }
                    }
                }
                .padding(.bottom, 6)
            }
            .padding(.horizontal, 4)
            BatteryChamberGauge(reading)
        }
    }
}

private struct TodayChargeTicker: View {
    let next: Date
    let full: Date
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let text = TodayFormat.nextCharge(next: next, full: full, now: station.now())
            Text(text)
                .publicText(PublicTextStyle(15, .semibold, tabular: true, maxScale: 1.25))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .contentTransition(.numericText(countsDown: true))
                .animation(PublicMotion.unlessReduced(PublicMotion.number, reduceMotion), value: text)
        }
    }
}

private struct TodayNearCapTicker: View {
    let full: Date
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.everyMinute) { _ in
            let text = "Full in \(TodayFormat.span(full.timeIntervalSince(station.now())))"
            Text(text)
                .publicText(PublicTextStyle(15, .semibold, tabular: true, maxScale: 1.25))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .contentTransition(.numericText(countsDown: true))
                .animation(PublicMotion.unlessReduced(PublicMotion.number, reduceMotion), value: text)
        }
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
                }
                .padding(.horizontal, 4)
                BatteryChamberGauge(nil)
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
