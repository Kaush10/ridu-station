import StationCore
import StationDesignKit
import SwiftUI

struct TodayDaySheet: View {
    let day: GameDay?
    @Environment(PublicStation.self) private var station

    var body: some View {
        let inputs = station.inputs
        let shown = day ?? inputs.clock.day(containing: inputs.now)
        let record = station.todayBoard.activity?.day(shown)
        StationDrawer(.fitted) {
            StationDrawerHeader(TodayFormat.title(of: shown))
            VStack(alignment: .leading, spacing: 12) {
                if let record, record.state != .unobserved || !record.milestones.isEmpty {
                    summary(record, bulbs: record.isToday && record.engagement != nil ? station.todayBoard.bulbs : [])
                    if !record.milestones.isEmpty {
                        milestones(record.milestones, catalog: inputs.catalog)
                    }
                } else if inputs.isReading && inputs.account.isLinked && shown == inputs.clock.day(containing: inputs.now) {
                    HStack(spacing: 10) {
                        PublicLoadingIndicator("Reading today’s activity").accessibilityHidden(true)
                        Text("Reading today’s activity…").publicText(PublicType.detail)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .publicSurface(.drawerGroup(radius: 16))
                } else {
                    unobserved
                }
            }
        }
    }

    private func summary(_ record: PublicActivity.Day, bulbs: [TodayBoard.Bulb]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if bulbs.isEmpty {
                HStack(spacing: 8) {
                    ActivityLamp(record.state == .full ? .done : record.state == .partial ? .coreDone : .off, size: 10)
                    Text(record.state == .unobserved ? "Milestone" : Self.verdict(record.state)).publicText(PublicType.bulbName)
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
        .publicSurface(.drawerGroup(radius: 16))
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
                let agentID: AgentID? = switch milestone {
                case .build(let agent, _, _): agent
                case .pull(let record): record.kind == .agent ? AgentID(record.itemID) : nil
                }
                let agent = agentID.flatMap { catalog.agent($0) }
                let title: String = switch milestone {
                case .build: "\(milestone.name ?? agent?.name ?? "An agent")'s build changed"
                case .pull(let record): record.name
                }
                let source = if case .pull = milestone { "Signal Search · S-Rank" } else { "Showcase" }
                HStack(spacing: 12) {
                    ZStack(alignment: .bottom) {
                        TodayCRTSocket(art: agent?.portrait, symbol: "person.fill", size: 40, radius: 10)
                        if let rarity = agent?.rarity.publicRarity { RarityLine(rarity).frame(width: 40) }
                    }
                    .clipShape(.rect(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .publicText(PublicType.rowTitle)
                            .lineLimit(1)
                        Text("\(source) · \(format.time(milestone.at))")
                            .publicText(PublicTextStyle(13, tabular: true, color: PublicColor.muted))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 12)
                .frame(minHeight: 62)
                .accessibilityElement(children: .combine)
            }
        }
        .publicSurface(.drawerGroup(radius: 16))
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
        .publicSurface(.drawerGroup(radius: 16))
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
        case .b, .unknown: nil
        }
    }
}
