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

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.trailingLabel == rhs.trailingLabel && lhs.rail == rhs.rail
            && lhs.doubleDrop == rhs.doubleDrop && lhs.doubleDropTimeLeft == rhs.doubleDropTimeLeft
            && lhs.codes == rhs.codes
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

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.items == rhs.items
    }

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

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.cover == rhs.cover && lhs.name == rhs.name && lhs.detail == rhs.detail
    }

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

private struct TodayCodesSlab: View, @MainActor Equatable {
    let card: TodayCodesCard
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var copied = false
    @State private var openings = 0

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.card == rhs.card
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                openings += 1
                navigation.present(.codes, on: .today)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        PublicFigure("\(card.count)", style: TodayDoubleDropCard.figure)
                        Text(card.count == 1 ? " new code" : " new codes").publicText(PublicType.rowTitle).lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                    if card.polychromes > 0 {
                        HStack(spacing: 6) {
                            PolychromeGlyph()
                                .frame(width: 18, height: 18)
                                .frame(width: 22, height: 22)
                                .background(PublicColor.artGround, in: .rect(cornerRadius: 6))
                                .crtGlass(radius: 6, depth: .strip)
                            Text("\(TodayFormat.number(card.polychromes)) Polychromes")
                                .publicText(PublicTextStyle(13, tabular: true, color: PublicColor.detail))
                        }
                        .padding(.top, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .sensoryFeedback(PublicHaptics.glassKey, trigger: openings)
            Spacer(minLength: 12)
            key
                .frame(maxWidth: .infinity)
                .frame(height: PublicMetric.keyCompact)
                .animation(PublicMotion.unlessReduced(PublicMotion.light, reduceMotion), value: card.key)
        }
        .padding(EdgeInsets(top: 14, leading: 14, bottom: 12, trailing: 12))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { TodaySurfaces.slabBacking }
        .sensoryFeedback(trigger: card.outcome) { _, outcome in
            switch outcome {
            case .success: PublicHaptics.success
            case .warning: PublicHaptics.warning
            case .error: PublicHaptics.failure
            case .none: nil
            }
        }
    }

    @ViewBuilder private var key: some View {
        switch card.key {
        case .redeem:
            LitKey("Redeem", compact: true, fillsWidth: true, action: redeem).transition(.opacity)
        case .copy:
            if let only = card.codes.first, card.codes.count == 1 {
                LitKey(copied ? "Copied" : "Copy code", compact: true, fillsWidth: true) {
                    EventsPasteboard.copy(only)
                    copied = true
                }
                .task(id: copied) {
                    guard copied else { return }
                    try? await Task.sleep(for: .seconds(1.5))
                    copied = false
                }
                .transition(.opacity)
            } else {
                LitKey("Copy codes", compact: true, fillsWidth: true) {
                    navigation.present(.codes, on: .today)
                }
                .transition(.opacity)
            }
        case .retry:
            LitKey("Try again", compact: true, fillsWidth: true, action: redeem).transition(.opacity)
        case .signIn:
            LitKey("Sign in", compact: true, fillsWidth: true) { navigation.present(.accountPage(.signIn), on: .today) }
                .transition(.opacity)
        case .redeeming:
            Button {} label: { ProgressView().tint(PublicColor.onLit) }
                .buttonStyle(.publicKey(.lit, compact: true, fillsWidth: true))
                .allowsHitTesting(false)
                .accessibilityLabel("Redeeming")
                .transition(.opacity)
        case .wait(let until):
            VisibleClock(.periodic(from: .now, by: 1)) {
                let text = "Again in \(TodayFormat.ticker(until.timeIntervalSince(station.now())))"
                Text(text)
                    .publicText(PublicType.keyLabel, color: PublicColor.muted)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(PublicMotion.unlessReduced(PublicMotion.number, reduceMotion), value: text)
            }
            .transition(.opacity)
        case .done(let redeemed):
            HStack(spacing: 6) {
                Image(systemName: redeemed > 0 ? "checkmark" : "minus")
                    .fixedPublicFont(.symbol(13, .bold))
                    .foregroundStyle(redeemed > 0 ? PublicColor.up : PublicColor.muted)
                Text(redeemed > 0 ? "\(redeemed) redeemed" : "Nothing new").publicText(PublicType.keyLabel)
            }
            .accessibilityElement(children: .combine)
            .transition(.opacity)
        }
    }

    private func redeem() {
        guard station.inputs.canRedeemCodes else { return navigation.present(.codes, on: .today) }
        let codes = card.sendable
        let revision = station.accountRevision
        Task {
            var feedback = RedemptionFeedback()
            redemption: for code in codes {
                guard !Task.isCancelled, station.accountRevision == revision else { return }
                feedback.record(await station.performRedemption(code))
                switch station.inputs.redemption(of: code).phase {
                case .rateLimited, .captchaRequired, .sessionExpired, .failed: break redemption
                default: continue
                }
            }
            if station.accountRevision == revision { StationSound.play(feedback.sound) }
        }
    }
}
