import StationCore
import StationDesignKit
import SwiftUI

/// Paper `1FI9-1`.
struct TodayDaySheet: View {
    let day: GameDay?
    @Environment(PublicStation.self) private var station

    var body: some View {
        let inputs = station.inputs
        let shown = day ?? inputs.clock.day(containing: inputs.now)
        let record = TodayBoard.day(shown, in: inputs)
        PublicSheet(TodayFormat.title(of: shown), size: .content) {
            VStack(alignment: .leading, spacing: 12) {
                if let record, record.state != .unobserved {
                    summary(record, bulbs: record.isToday ? TodayBoard(inputs).bulbs : [])
                    if !record.milestones.isEmpty {
                        milestones(record.milestones, catalog: inputs.catalog)
                    }
                } else {
                    unobserved
                }
            }
            .padding(.top, 2)
        }
    }

    private func summary(_ record: PublicActivity.Day, bulbs: [TodayBoard.Bulb]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if bulbs.isEmpty {
                HStack(spacing: 8) {
                    ActivityLamp(record.state == .full ? .done : record.state == .partial ? .coreDone : .off, size: 10)
                    Text(Self.verdict(record.state)).publicText(PublicType.bulbName)
                }
                .accessibilityElement(children: .combine)
            } else {
                PublicBulbs(bulbs.map { PublicBulb(TodayFormat.name(of: $0.daily), lit: $0.isDone) })
            }
            HStack(alignment: .top, spacing: 12) {
                if let engagement = record.engagement {
                    figure("\(engagement.current)", unit: " of \(engagement.max)", label: "ENGAGEMENT")
                }
                if !record.milestones.isEmpty {
                    figure("\(record.milestones.count)", unit: nil,
                           label: record.milestones.count == 1 ? "MILESTONE" : "MILESTONES")
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(.well(radius: 16))
    }

    private func figure(_ value: String, unit: String?, label: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            PublicFigure(value, unit: unit, style: PublicType.figureLarge)
            Text(label).publicText(PublicType.kicker)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func milestones(_ milestones: [PublicActivity.Milestone], catalog: PublicCatalog) -> some View {
        let format = TodayFormat()
        return VStack(spacing: 0) {
            ForEach(Array(milestones.enumerated()), id: \.offset) { index, milestone in
                if index > 0 { TodayHairline(inset: 64) }
                let agent = catalog.agent(milestone.agent)
                HStack(spacing: 12) {
                    ZStack(alignment: .bottom) {
                        TodayCRTSocket(art: agent?.portrait, symbol: "person.fill", size: 40, radius: 10)
                        if let rarity = agent?.rarity.publicRarity { RarityLine(rarity).frame(width: 40) }
                    }
                    .clipShape(.rect(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(milestone.name ?? agent?.name ?? "An agent")'s build changed")
                            .publicText(PublicType.rowTitle)
                            .lineLimit(1)
                        Text("Showcase · \(format.time(milestone.at))")
                            .publicText(PublicTextStyle(13, tabular: true, color: PublicColor.muted))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 62)
                .accessibilityElement(children: .combine)
            }
        }
        .publicSurface(.well(radius: 16))
    }

    private var unobserved: some View {
        HStack(spacing: 12) {
            ActivityLamp(.off, size: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text("Not observed").publicText(PublicType.rowTitle)
                Text("The app didn't read HoYoLAB this day.").publicText(PublicTextStyle(13, color: PublicColor.muted))
            }
        }
        .padding(EdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 16))
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(.well(radius: 16))
        .accessibilityElement(children: .combine)
    }

    private static func verdict(_ state: PublicActivity.State) -> String {
        switch state {
        case .full: "Full daily"
        case .partial: "Partial"
        case .noEngagement: "No engagement"
        case .unobserved: "Not observed"
        }
    }
}

private extension Rarity {
    var publicRarity: PublicRarity? {
        switch self {
        case .s: .s
        case .a: .a
        case .b: nil
        }
    }
}
