import StationPublicUI
import StationDesignKit
import SwiftUI

public struct PublicEndgameEventsWidgetView: View {
    let face: PublicWidgetFace
    let size: PublicWidgetSize

    public init(face: PublicWidgetFace, size: PublicWidgetSize) {
        self.face = face
        self.size = size
    }

    private var format: PublicWidgetFormat { PublicWidgetFormat() }

    public var body: some View {
        Group {
            if size == .medium { medium } else { small }
        }
        .widgetSlab(size)
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let lead = face.endgame.closingFirst {
                HStack(spacing: 6) {
                    Text(lead.isAssault ? "ASSAULT" : "SHIYU").publicText(WidgetType.kicker)
                    Spacer()
                    WidgetLamp(tone: lamp(lead))
                }
                closes(lead, style: WidgetType.figure).padding(.top, 6)
                detail(lead).padding(.top, 2)
            } else {
                Text("ENDGAME").publicText(WidgetType.kicker)
                PublicFigure("—", style: WidgetType.figure.colored(WidgetInk.dash)).padding(.top, 6)
                Text(noClock).publicText(WidgetType.line).lineLimit(1)
            }
            Spacer(minLength: 6)
            VStack(spacing: 4) {
                if let other = face.endgame.other {
                    footer(shortTitle(other), PublicWidgetFormat.span(other.closes.timeIntervalSince(face.date)))
                }
                footer("Events", eventsLine)
            }
        }
    }

    private var medium: some View {
        HStack(alignment: .top, spacing: 14) {
            column(face.endgame.assault, title: "DEADLY ASSAULT")
            WidgetHairline()
            VStack(alignment: .leading, spacing: 0) {
                shiyu
                WidgetHairline(vertical: false).padding(.vertical, 10)
                Link(destination: PublicWidgetLinks.events) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("EVENTS").publicText(WidgetType.kicker)
                        Text(eventsLine).publicText(WidgetType.headline).padding(.top, 4)
                        if let next = face.events.nextEnds {
                            Text("Next ends \(format.weekdayMonthDay(PublicWidgetFormat.closing(next)))").publicText(WidgetType.quiet).padding(.top, 2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func column(_ clock: PublicWidgetFace.EndgameClock?, title: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                WidgetLamp(tone: clock.map(lamp) ?? .off)
                Text(title).publicText(WidgetType.kicker).lineLimit(1)
            }
            if let clock {
                closes(clock, style: WidgetType.figure).padding(.top, 6)
                if case .deadlyAssault(let stars, let maxStars, _) = clock.mode {
                    WidgetStars(earned: stars ?? 0, total: maxStars).padding(.top, 2)
                }
                Spacer(minLength: 6)
                if case .deadlyAssault(_, _, let score?) = clock.mode {
                    Text("\(PublicWidgetFormat.number(score)) points").publicText(WidgetType.rowTitle)
                }
                Text("Closes \(format.weekdayTime(PublicWidgetFormat.closing(clock.closes)))").publicText(WidgetType.quiet).padding(.top, 2)
            } else {
                PublicFigure("—", style: WidgetType.figure.colored(WidgetInk.dash)).padding(.top, 6)
                Text(noClock).publicText(WidgetType.quiet)
                Spacer(minLength: 0)
            }
        }
        .frame(width: 150, alignment: .leading)
    }

    @ViewBuilder private var shiyu: some View {
        HStack(spacing: 6) {
            WidgetLamp(tone: face.endgame.shiyu.map(lamp) ?? .off)
            Text("SHIYU DEFENSE").publicText(WidgetType.kicker)
        }
        if let clock = face.endgame.shiyu {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                PublicFigure(PublicWidgetFormat.span(clock.closes.timeIntervalSince(face.date)), style: WidgetType.figureMid)
                if case .shiyuDefense(let rating?) = clock.mode {
                    Text(rating).publicText(WidgetType.rating)
                }
            }
            .padding(.top, 4)
            Text("Resets \(format.weekdayMonthDay(PublicWidgetFormat.closing(clock.closes)))").publicText(WidgetType.quiet)
        } else {
            Text(noClock).publicText(WidgetType.quiet).padding(.top, 4)
        }
    }

    private func closes(_ clock: PublicWidgetFace.EndgameClock, style: PublicTextStyle) -> some View {
        let left = PublicWidgetFormat.closesIn(clock.closes.timeIntervalSince(face.date))
        return HStack(alignment: .firstTextBaseline, spacing: 4) {
            PublicFigure("\(left.value)\(left.unit)", style: style)
            Text("left").publicText(WidgetType.unit)
        }
    }

    @ViewBuilder private func detail(_ clock: PublicWidgetFace.EndgameClock) -> some View {
        switch clock.mode {
        case .deadlyAssault(let stars, let maxStars, _): WidgetStars(earned: stars ?? 0, total: maxStars)
        case .shiyuDefense(let rating):
            let label = rating.map { "Best \($0)" }
                ?? (face.battery.reading == .unlinked
                    ? "Resets \(format.weekdayMonthDay(PublicWidgetFormat.closing(clock.closes)))"
                    : "Not cleared yet")
            Text(label).publicText(WidgetType.line)
        }
    }

    private func footer(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).publicText(WidgetType.rowTitle)
            Spacer()
            Text(value).publicText(WidgetType.quiet)
        }
    }

    private func shortTitle(_ clock: PublicWidgetFace.EndgameClock) -> String {
        switch clock.mode {
        case .deadlyAssault: "Assault"
        case .shiyuDefense(let rating): rating.map { "Shiyu \($0)" } ?? "Shiyu"
        }
    }

    private var noClock: String { face.proxy == nil ? "Link a proxy" : "Between cycles" }

    private var eventsLine: String {
        if let toClaim = face.events.toClaim { return toClaim == 0 ? "All claimed" : "\(toClaim) to claim" }
        return "\(face.events.running) running"
    }

    private func lamp(_ clock: PublicWidgetFace.EndgameClock) -> WidgetLamp.Tone {
        clock.isClosingSoon(at: face.date) ? .amber : .green
    }
}
