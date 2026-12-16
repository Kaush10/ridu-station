import StationCore
import StationDesignKit
import SwiftUI

struct TodayRailItem: Identifiable, Equatable {
    let id: String
    let cover: URL?
    let name: String
    let detail: String
    let isClaimed: Bool

    init(_ event: PublicEventRow, now: Date) {
        id = event.id
        cover = event.cover
        name = event.name
        detail = TodayFormat.cardDetail(event, now: now)
        isClaimed = event.isClaimed
    }
}

struct TodayActiveNow: View, @MainActor Equatable {
    let trailingLabel: String?
    let rail: [TodayRailItem]
    let doubleDrop: TodayBoard.DoubleDropCard?
    let doubleDropTimeLeft: String?
    let codes: TodayCodesCard?

    init(active: TodayBoard.ActiveNow, codes: TodayCodesCard?, now: Date) {
        trailingLabel = if active.claimable > 0 {
            active.allClaimed ? "All claimed" : "\(active.toClaim) to claim"
        } else {
            nil
        }
        rail = active.rail.map { TodayRailItem($0, now: now) }
        doubleDrop = active.doubleDrop
        doubleDropTimeLeft = active.doubleDrop.map { TodayFormat.left($0.ends.timeIntervalSince(now)) }
        self.codes = codes
    }

    var body: some View {
        if !rail.isEmpty || doubleDrop != nil || codes != nil {
            VStack(alignment: .leading, spacing: 10) {
                TodaySectionHeader("Active now", trailing: trailingLabel.map { Text($0) })
                if !rail.isEmpty {
                    TodayRail(items: rail).equatable()
                }
                if doubleDrop != nil || codes != nil {
                    HStack(spacing: 10) {
                        if let drop = doubleDrop, let timeLeft = doubleDropTimeLeft {
                            TodayDoubleDropCard(drop: drop, timeLeft: timeLeft).equatable()
                        }
                        if let codes { TodayCodesSlab(card: codes).equatable() }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

private struct TodayRail: View, @MainActor Equatable {
    let items: [TodayRailItem]

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 12) {
                ForEach(items) { item in
                    TodayEventCard(item: item).equatable()
                }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned)
        .contentMargins(.horizontal, PublicMetric.gutter, for: .scrollContent)
        .padding(.horizontal, -PublicMetric.gutter)
    }
}

private struct TodayEventCard: View, @MainActor Equatable {
    let item: TodayRailItem
    @State private var openings = 0
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.item == rhs.item
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Button {
                openings += 1
                navigation.present(.event(item.id), on: .today)
            } label: {
                TodayEventCardFace(cover: item.cover, name: item.name, detail: item.detail).equatable()
            }
            .buttonStyle(TodayCardButtonStyle())
            .sensoryFeedback(PublicHaptics.glassKey, trigger: openings)
            .accessibilityLabel(item.name)
            .accessibilityValue(item.detail)
            .accessibilityHint("Opens the event")
            PublicTick(claimed: item.isClaimed, label: "\(item.name) claimed") {
                Task { await station.setClaimed(!item.isClaimed, eventID: item.id) }
            }
            .frame(width: 40, height: 40)
            .padding(EdgeInsets(top: 0, leading: 0, bottom: 12, trailing: 10))
        }
    }
}

private struct TodayEventCardFace: View, @MainActor Equatable {
    let cover: URL?
    let name: String
    let detail: String

    var body: some View {
        VStack(spacing: 0) {
            artwork
                .frame(height: 136)
                .padding(EdgeInsets(top: 6, leading: 6, bottom: 0, trailing: 6))
            VStack(alignment: .leading, spacing: 3) {
                Text(name).publicText(PublicType.rowTitle).lineLimit(1)
                Text(detail)
                    .publicText(Self.detailStyle)
                    .lineLimit(1)
                    .contentTransition(.numericText())
            }
            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
            .padding(EdgeInsets(top: 10, leading: 14, bottom: 12, trailing: 60))
        }
        .frame(width: 280)
        .background { PublicMorphSurface(TodaySurfaces.eventCard) }
        .contentShape(.rect(cornerRadius: PublicRadius.banner))
    }

    @ViewBuilder private var artwork: some View {
        if let cover {
            CRTArt(cover, radius: PublicRadius.bannerScreen, depth: .card)
        } else {
            PublicColor.artGround
                .clipShape(.rect(cornerRadius: PublicRadius.bannerScreen))
                .crtGlass(radius: PublicRadius.bannerScreen, depth: .card)
                .accessibilityHidden(true)
        }
    }

    private static let detailStyle = PublicTextStyle(13, tabular: true, color: PublicColor.detail)
}

/// Area Patrol drops discs, so it points to Agents' disc picks.
private struct TodayDoubleDropCard: View, @MainActor Equatable {
    let drop: TodayBoard.DoubleDropCard
    let timeLeft: String
    @State private var openings = 0
    @Environment(\.openURL) private var openURL
    @Environment(\.publicLinkScheme) private var linkScheme

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.drop == rhs.drop && lhs.timeLeft == rhs.timeLeft
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("2×").publicText(Self.figure)
                Text(TodayFormat.doubleDropName(drop.drop)).publicText(PublicType.rowTitle).lineLimit(1)
                Text("Drops doubled · \(timeLeft) left")
                    .publicText(PublicTextStyle(13, tabular: true, color: PublicColor.detail))
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            if drop.drop == .areaPatrol {
                Button {
                    openings += 1
                    openURL(PublicLink.url(to: .agents, scheme: linkScheme))
                } label: {
                    HStack {
                        Text("Disc picks in Agents").publicText(PublicTextStyle(13, .medium, color: PublicColor.figureDim))
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .fixedPublicFont(.symbol(11, .semibold))
                            .foregroundStyle(PublicColor.faint)
                    }
                    .padding(.top, 10)
                    .overlay(alignment: .top) { Rectangle().fill(PublicColor.hairline).frame(height: 1) }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .sensoryFeedback(PublicHaptics.glassKey, trigger: openings)
            }
        }
        .padding(EdgeInsets(top: 14, leading: 14, bottom: 12, trailing: 14))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { TodaySurfaces.slabBacking }
    }

    static let figure = PublicTextStyle(30, .bold, expanded: true, tracking: -0.02, tabular: true, maxScale: 1.2)
}

/// A preview of the codes drawer, in every state. The drawer owns redeeming, so a tap here only ever opens it.
private struct TodayCodesSlab: View, @MainActor Equatable {
    let card: TodayCodesCard
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var openings = 0

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.card == rhs.card
    }

    var body: some View {
        Button {
            openings += 1
            navigation.present(.codes, on: .today)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    if card.polychromes > 0 {
                        HStack(spacing: 7) {
                            PolychromeGlyph().frame(width: 26, height: 26)
                            PublicFigure(TodayFormat.number(card.polychromes), style: TodayDoubleDropCard.figure)
                        }
                        Text("\(card.titleCount) \(card.title)").publicText(PublicType.rowTitle).lineLimit(1)
                    } else {
                        PublicFigure("\(card.titleCount)", style: TodayDoubleDropCard.figure)
                        Text(card.title).publicText(PublicType.rowTitle).lineLimit(1)
                    }
                    status
                }
                Spacer(minLength: 12)
                HStack {
                    Text(card.hasReceipt ? "Review results" : "Open codes")
                        .publicText(PublicTextStyle(13, .medium, color: PublicColor.figureDim))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .fixedPublicFont(.symbol(11, .semibold))
                        .foregroundStyle(PublicColor.faint)
                }
                .padding(.top, 10)
                .overlay(alignment: .top) { Rectangle().fill(PublicColor.hairline).frame(height: 1) }
            }
            .padding(EdgeInsets(top: 14, leading: 14, bottom: 12, trailing: 14))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background { TodaySurfaces.slabBacking }
            .contentShape(.rect(cornerRadius: PublicRadius.slab))
            .animation(PublicMotion.unlessReduced(PublicMotion.number, reduceMotion), value: card)
        }
        .buttonStyle(TodayCardButtonStyle())
        .sensoryFeedback(PublicHaptics.glassKey, trigger: openings)
        .accessibilityLabel("\(card.titleCount) \(card.title)")
        .accessibilityValue(card.polychromes > 0
                            ? "\(TodayFormat.number(card.polychromes)) Polychromes, \(card.detail)" : card.detail)
        .accessibilityHint(card.hasReceipt ? "Opens redemption results" : "Opens redemption codes")
    }

    private var status: some View {
        HStack(spacing: 5) {
            switch card.status {
            case .redeeming:
                ProgressView()
                    .controlSize(.mini)
                    .tint(PublicColor.detail)
                    .frame(width: 13, height: 13)
            case .done(let redeemed) where redeemed > 0:
                Image(systemName: "checkmark")
                    .fixedPublicFont(.symbol(11, .bold))
                    .foregroundStyle(PublicColor.up)
            default:
                EmptyView()
            }
            Text(card.detail)
                .publicText(PublicTextStyle(13, color: needsYou ? PublicColor.amber : PublicColor.detail))
                .lineLimit(1)
        }
    }

    private var needsYou: Bool {
        switch card.status {
        case .retry, .signIn, .partial: true
        default: false
        }
    }
}
