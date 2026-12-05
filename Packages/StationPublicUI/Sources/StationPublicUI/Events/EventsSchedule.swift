import StationCore
import StationDesignKit
import SwiftUI

/// Paper `1DYS-1`.
struct EventsDoubleDropsSection: View {
    let drops: [EventsBoard.DoubleDrop]
    let now: Date
    let format: EventsFormat

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            EventsSectionHeader(title: "Double drops", count: drops.contains(where: \.isActive) ? nil : "None this week")
            PublicSlab(padding: EdgeInsets()) {
                VStack(spacing: 0) {
                    ForEach(Array(drops.enumerated()), id: \.element.id) { index, drop in
                        if index > 0 { EventsHairline(leading: 68) }
                        row(drop)
                    }
                }
            }
        }
        .padding(EdgeInsets(top: 28, leading: PublicMetric.gutter, bottom: 0, trailing: PublicMetric.gutter))
    }

    private func row(_ drop: EventsBoard.DoubleDrop) -> some View {
        HStack(spacing: 12) {
            Text("2×")
                .publicText(EventsStyle.dropKey, color: drop.isActive ? EventsStyle.activeDrop : EventsStyle.faint)
                .modifier(DropGlow(lit: drop.isActive))
                .frame(width: 44, height: 44)
                .publicSurface(EventsStyle.dropSocket)
            VStack(alignment: .leading, spacing: 3) {
                Text(drop.name).publicText(PublicType.rowTitle).lineLimit(1)
                if drop.isActive {
                    HStack(spacing: 6) {
                        EventsLamp()
                        Text("\(Text("Active").foregroundStyle(PublicColor.up).fontWeight(.semibold)) · ends \(format.weekdayDay(drop.window.end))")
                            .publicText(PublicType.detail)
                            .lineLimit(1)
                    }
                } else {
                    Text("Starts \(format.weekdayDay(drop.window.start)) · \(EventsFormat.length(drop.window))")
                        .publicText(PublicType.detail)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            figure(drop).frame(width: 56, alignment: .trailing)
        }
        .padding(.leading, 12)
        .padding(.trailing, 16)
        .frame(height: 66)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func figure(_ drop: EventsBoard.DoubleDrop) -> some View {
        if drop.isActive {
            let left = EventsFormat.remaining(drop.window.end.timeIntervalSince(now))
            PublicFigure(left.value, unit: "\(left.unit) left", style: EventsStyle.rowFigure, unitStyle: EventsStyle.rowUnit)
        } else {
            let wait = EventsFormat.remaining(drop.window.start.timeIntervalSince(now))
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text("in ").publicText(EventsStyle.rowUnit)
                PublicFigure(wait.value, unit: wait.unit, style: EventsStyle.rowFigure.colored(PublicColor.figureDim),
                             unitStyle: EventsStyle.rowUnit)
            }
        }
    }

    private struct DropGlow: ViewModifier {
        let lit: Bool

        func body(content: Content) -> some View {
            if lit { content.publicGlow(Color(rgba: 0x39D35399), radius: 4) } else { content }
        }
    }
}

/// Paper `1EPB-1`, `1LYA-1`.
struct EventsComingSection: View {
    let coming: EventsBoard.Coming
    let now: Date
    let format: EventsFormat
    let catalog: PublicCatalog
    var onOpen: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            EventsSectionHeader(title: "Coming").padding(.trailing, PublicMetric.gutter)
            if !coming.banners.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(coming.banners) { banner in
                            let wait = EventsFormat.remaining(banner.window.start.timeIntervalSince(now))
                            BannerCard(title: banner.name,
                                       detail: "\(banner.featured.first.map { "\($0) · " } ?? "")from \(format.weekdayDay(banner.window.start))",
                                       art: banner.featured.first.flatMap { catalog.agent(named: $0)?.portrait },
                                       rarity: .s, lead: "in ", figure: wait.value, unit: wait.unit)
                                .frame(width: 300)
                        }
                    }
                    .padding(.trailing, PublicMetric.gutter)
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
            }
            let rows = coming.days.compactMap { day in EventsFormat.coming(day).map { (day: day.starts, line: $0) } }
            let unannounced = coming.banners.isEmpty ? coming.unannounced : nil
            if !rows.isEmpty || unannounced != nil {
                PublicSlab(padding: EdgeInsets()) {
                    VStack(spacing: 0) {
                        ForEach(rows.indices, id: \.self) { index in
                            if index > 0 { EventsHairline(leading: 76) }
                            Button { onOpen(rows[index].line.eventID) } label: { row(day: rows[index].day, line: rows[index].line) }
                                .buttonStyle(EventsRowStyle())
                        }
                        if let unannounced {
                            if !rows.isEmpty { EventsHairline(leading: 76) }
                            unannouncedRow(unannounced)
                        }
                    }
                }
                .padding(.top, 4)
                .padding(.trailing, PublicMetric.gutter)
            }
        }
        .padding(EdgeInsets(top: 28, leading: PublicMetric.gutter, bottom: 0, trailing: 0))
    }

    private func row(day: Date, line: EventsFormat.ComingLine) -> some View {
        HStack(spacing: 12) {
            dateColumn(format.dayCaps(day), format.weekday(day), dim: false)
            VStack(alignment: .leading, spacing: 3) {
                Text(line.title).publicText(PublicType.rowTitle).lineLimit(1)
                Text(line.detail).publicText(PublicType.detail).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            switch line.trailing {
            case .none:
                EmptyView()
            case .doubleDrop:
                Text("2×").publicText(EventsStyle.comingDrop)
            case .polychromes(let total):
                HStack(spacing: 4) {
                    PolychromeGlyph().frame(width: 18, height: 18)
                    Text(total.formatted(.number.locale(EventsFormat.locale))).publicText(EventsStyle.comingFigure)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(EventsFormat.polychromes(total))
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 16)
        .frame(height: 58)
        .contentShape(Rectangle())
    }

    private func unannouncedRow(_ unannounced: EventsBoard.Unannounced) -> some View {
        HStack(spacing: 12) {
            dateColumn(format.dayCaps(unannounced.at), format.weekday(unannounced.at), dim: true)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(unannounced.version) banners").publicText(PublicType.rowTitle, color: PublicColor.figureDim)
                Text("Not announced · teasers only").publicText(PublicType.detail, color: PublicColor.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            EventsLamp(lit: false)
        }
        .padding(.leading, 14)
        .padding(.trailing, 16)
        .frame(height: 58)
        .accessibilityElement(children: .combine)
    }

    private func dateColumn(_ date: String, _ weekday: String, dim: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(date).publicText(EventsStyle.date, color: dim ? PublicColor.muted : PublicColor.text)
            Text(weekday).publicText(EventsStyle.weekday, color: dim ? EventsStyle.faint : PublicColor.muted)
        }
        .frame(width: 50, alignment: .leading)
    }
}
