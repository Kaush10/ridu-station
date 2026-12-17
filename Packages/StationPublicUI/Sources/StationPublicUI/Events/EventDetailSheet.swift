import StationCore
import StationDesignKit
import SwiftUI

struct EventDetailSheet: View {
    let query: String?
    @Environment(PublicStation.self) private var station

    var body: some View {
        let inputs = station.inputs
        let board = station.eventsBoard
        let format = EventsFormat(region: inputs.region)
        let current = event(board: board, inputs: inputs)
        StationDrawer(.heroPeek) {
            if let current {
                EventDetailBody(event: current, now: inputs.now, format: format, catalog: inputs.catalog,
                                companion: inputs.companion, fallbackCover: board.versionCover,
                                remoteArt: inputs.remoteArt)
            } else if inputs.events == nil {
                EventDetailLoading().stationHero()
            } else {
                Text("Event not running.")
                    .publicText(EventsStyle.summary)
                    .stationHero()
            }
        } footer: {
            if let current {
                EventDetailClaimFooter(event: current)
            }
        }
    }

    private func event(board: EventsBoard, inputs: PublicInputs) -> PublicEventRow? {
        if let query { return EventsBoard.event(query, in: inputs) }
        return Self.headline(board)
    }

    static func headline(_ board: EventsBoard) -> PublicEventRow? {
        let running = board.toClaim + board.claimed
        return running.filter { $0.cover != nil }.max { $0.ends.timeIntervalSince($0.starts) < $1.ends.timeIntervalSince($1.starts) }
            ?? running.first
    }
}

struct EventDetailLoading: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PublicLoadingIndicator("Loading event")
                .frame(maxWidth: .infinity, minHeight: 193)
                .publicSurface(.well(radius: 18))
                .padding(3)
                .publicSurface(.drawerTile(radius: 20))
            PublicLoadingLine(width: 220, height: 24)
            PublicLoadingLine(width: 130)
        }
        .accessibilityElement(children: .combine)
    }
}

struct EventDetailBody: View {
    let event: PublicEventRow
    let now: Date
    let format: EventsFormat
    let catalog: PublicCatalog
    var companion: PublicCompanionState = PublicCompanionState()
    var fallbackCover: URL?
    var remoteArt = true
    @Environment(PublicStation.self) private var station

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            EventsScreenArt(art: EventsArt(event, catalog: catalog, companion: companion, fallbackCover: fallbackCover),
                            radius: 17, depth: .card, remoteArt: remoteArt)
                .frame(height: 193)
                .padding(3)
                .publicSurface(.drawerTile(radius: 20))
            Text(event.name).publicText(EventsStyle.sheetTitle).fixedSize(horizontal: false, vertical: true)
            timeWell
            EventRewards(rewards: event.rewards, catalog: catalog, remoteArt: remoteArt,
                         claimControl: event.isClaimable ? EventClaimControl(claimed: event.isClaimed) {
                             Task { await station.setClaimed(!event.isClaimed, eventID: event.id) }
                         } : nil)
        }
        .stationHero()
        if !event.summary.isEmpty {
            Text(event.summary).publicText(EventsStyle.summary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var timeWell: some View {
        let started = event.starts <= now
        let target = started ? event.ends : event.starts
        return PublicWell(padding: EdgeInsets(top: 14, leading: 14, bottom: 12, trailing: 14), radius: 16) {
            VStack(spacing: 12) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(started ? "TIME LEFT" : "STARTS IN").publicText(EventsStyle.kicker)
                        EventsCountdownText(parts: EventsFormat.countdown(target.timeIntervalSince(now)), style: EventsStyle.timeLeft,
                                            unitStyle: EventsStyle.timeLeftUnit,
                                            color: event.isUrgent ? PublicColor.amber : PublicColor.text)
                    }
                    Spacer(minLength: 12)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Ends \(format.weekdayDay(event.ends))").publicText(PublicType.rowTitle)
                        Text("\(format.time(event.ends)) · \(started ? "began" : "starts") \(format.day(event.starts))")
                            .publicText(PublicTextStyle(13, color: PublicColor.muted))
                    }
                    .padding(.bottom, 3)
                }
                EventsSpanBar(start: event.starts, end: event.ends, now: now)
            }
            .accessibilityElement(children: .combine)
        }
    }

}

struct EventDetailClaimFooter: View {
    let event: PublicEventRow
    @Environment(PublicStation.self) private var station
    @Environment(\.stationSheetSurface) private var sheetSurface

    var body: some View {
        if sheetSurface == .solid, event.isClaimable {
            let claimed = event.isClaimed
            Button {
                Task { await station.setClaimed(!claimed, eventID: event.id) }
            } label: {
                HStack(spacing: 8) {
                    EventsGlyph.claimCheck
                        .stroke(claimed ? PublicColor.up : PublicColor.onLit,
                                style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
                        .frame(width: 20, height: 20)
                    Text(claimed ? "Claimed" : "Mark claimed").contentTransition(.opacity)
                }
            }
            .buttonStyle(PublicKeyStyle(kind: claimed ? .metal : .lit, height: 56, label: EventsStyle.bigKey))
            .animation(PublicMotion.light, value: claimed)
            .sensoryFeedback(PublicHaptics.success, trigger: claimed) { _, now in now }
            .accessibilityHint(claimed ? "Marks it not claimed" : "")
            .padding(EdgeInsets(top: 10, leading: PublicMetric.gutter, bottom: 10, trailing: PublicMetric.gutter))
        }
    }
}

struct EventClaimControl {
    let claimed: Bool
    let toggle: () -> Void
}

struct EventsSpanBar: View {
    let share: Double

    init(start: Date, end: Date, now: Date) {
        share = end > start ? min(max(now.timeIntervalSince(start) / end.timeIntervalSince(start), 0), 1) : 0
    }

    var body: some View {
        GeometryReader { box in
            let x = box.size.width * share
            ZStack(alignment: .topLeading) {
                Capsule().fill(Color(rgba: 0xFFFFFF14)).frame(height: 6).offset(y: 3)
                Capsule()
                    .fill(LinearGradient(colors: [PublicColor.dimMetal, PublicColor.machined], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(6, x), height: 6)
                    .offset(y: 3)
                PublicSurface(shape: .rounded(2), paints: [.solid(PublicColor.white)], shadows: [.outer(0, 0, 8, 0, 0xFFFFFF73)])
                    .equatable()
                    .frame(width: 3, height: 18)
                    .offset(x: min(max(0, x - 1.5), box.size.width - 3), y: -3)
            }
        }
        .frame(height: 12)
        .accessibilityHidden(true)
    }
}

struct EventRewards: View {
    let rewards: [String]
    let catalog: PublicCatalog
    var remoteArt = true
    var claimControl: EventClaimControl? = nil
    @Environment(\.stationSheetSurface) private var sheetSurface

    var body: some View {
        if !rewards.isEmpty || (sheetSurface == .glass && claimControl != nil) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 8) {
                    Text("Rewards").publicText(EventsStyle.groupTitle).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    if sheetSurface == .glass, let claimControl {
                        Button(action: claimControl.toggle) {
                            HStack(spacing: 6) {
                                if claimControl.claimed {
                                    Image(systemName: "checkmark")
                                        .fixedPublicFont(.symbol(11, .bold))
                                        .foregroundStyle(PublicColor.up)
                                } else {
                                    Circle()
                                        .strokeBorder(PublicColor.glassMuted, lineWidth: 1.4)
                                        .frame(width: 11, height: 11)
                                }
                                Text(claimControl.claimed ? "Claimed" : "Not claimed")
                                    .publicText(PublicTextStyle(12, .semibold,
                                                                color: claimControl.claimed ? PublicColor.up : PublicColor.glassPillInk,
                                                                maxScale: 1.2))
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 28)
                            .stationInteractiveGlass(in: Capsule())
                        }
                        .buttonStyle(.plain)
                        // The plain glass pill has no press tick of its own: claiming lands success, un-claiming a light key.
                        .sensoryFeedback(trigger: claimControl.claimed) { _, now in
                            now ? PublicHaptics.success : PublicHaptics.glassKey
                        }
                        .accessibilityHint(claimControl.claimed ? "Marks it not claimed" : "Marks it claimed")
                    }
                }
                if !rewards.isEmpty {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                              alignment: .leading, spacing: 8) {
                        ForEach(Array(rewards.enumerated()), id: \.offset) { _, reward in
                            EventRewardTile(tile: EventRewardTile.Tile(reward, catalog: catalog), remoteArt: remoteArt)
                        }
                    }
                }
            }
        }
    }
}

struct EventRewardTile: View {
    struct Tile: Hashable {
        let name: String
        let kind: String
        let art: EventsArt

        init(_ reward: String, catalog: PublicCatalog) {
            let titlePrefix = "event title "
            if reward.lowercased().hasPrefix(titlePrefix) {
                name = String(reward.dropFirst(titlePrefix.count))
                kind = "Event title"
                art = .none
            } else if let bangboo = catalog.bangboos.first(where: { $0.name.caseInsensitiveCompare(reward) == .orderedSame }) {
                name = bangboo.name
                kind = "Bangboo"
                art = bangboo.portrait.map(EventsArt.reward) ?? .none
            } else if let agent = catalog.agent(named: reward) {
                name = agent.name
                kind = "Agent"
                art = .reward(agent.portrait)
            } else if let engine = catalog.wEngines.first(where: { $0.name.caseInsensitiveCompare(reward) == .orderedSame }) {
                name = engine.name
                kind = "W-Engine"
                art = .reward(engine.icon)
            } else if reward.hasSuffix(" Pass") {
                name = String(reward.dropLast(" Pass".count))
                kind = "Pass"
                art = .none
            } else {
                name = reward
                kind = "Missions"
                art = reward.contains("Polychrome") ? .polychrome : .none
            }
        }
    }

    let tile: Tile
    var remoteArt = true

    var body: some View {
        HStack(spacing: 10) {
            EventsScreenArt(art: tile.art, radius: 10, remoteArt: remoteArt)
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 0) {
                Text(tile.name).publicText(EventsStyle.rewardName).lineLimit(1).minimumScaleFactor(0.85)
                Text(tile.kind).publicText(PublicTextStyle(12, color: PublicColor.muted)).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .publicSurface(.drawerTile(radius: 14))
        .accessibilityElement(children: .combine)
    }
}
