import StationCore
import StationDesignKit
import SwiftUI

struct TodayActiveNow: View {
    let board: TodayBoard
    @Environment(PublicStation.self) private var station

    var body: some View {
        let active = board.activeNow
        let codes = TodayCodesCard(EventsBoard.codes(station.inputs))
        if !active.rail.isEmpty || active.doubleDrop != nil || codes != nil {
            VStack(alignment: .leading, spacing: 10) {
                TodaySectionHeader("Active now", trailing: trailing)
                if !active.rail.isEmpty {
                    TodayRail(events: active.rail)
                }
                if active.doubleDrop != nil || codes != nil {
                    HStack(spacing: 10) {
                        if let drop = active.doubleDrop { TodayDoubleDropCard(drop: drop) }
                        if let codes { TodayCodesSlab(card: codes) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var trailing: Text? {
        let active = board.activeNow
        guard active.claimable > 0 else { return nil }
        return active.allClaimed ? Text("All claimed") : Text("\(active.toClaim) to claim")
    }
}

private struct TodayRail: View {
    let events: [PublicEventRow]
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 12) {
                ForEach(events) { event in
                    TodayEventCard(event: event, now: station.inputs.now) {
                        navigation.present(.event(event.id), on: .today)
                    } tick: {
                        Task { await station.setClaimed(!event.isClaimed, eventID: event.id) }
                    }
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

private struct TodayEventCard: View {
    let event: PublicEventRow
    let now: Date
    let open: () -> Void
    let tick: () -> Void
    @State private var openings = 0

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Button {
                openings += 1
                open()
            } label: {
                VStack(spacing: 0) {
                    CRTArt(event.cover, radius: 14, depth: .card)
                        .frame(height: 136)
                        .padding(EdgeInsets(top: 6, leading: 6, bottom: 0, trailing: 6))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(event.name).publicText(PublicType.rowTitle).lineLimit(1)
                        Text(TodayFormat.cardDetail(event, now: now))
                            .publicText(PublicTextStyle(13, tabular: true, color: PublicColor.detail))
                            .lineLimit(1)
                            .contentTransition(.numericText())
                    }
                    .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                    .padding(EdgeInsets(top: 10, leading: 14, bottom: 12, trailing: 60))
                }
                .frame(width: 280)
                .background { Self.surface.equatable() }
                .contentShape(.rect(cornerRadius: 20))
            }
            .buttonStyle(TodayCardButtonStyle())
            .sensoryFeedback(PublicHaptics.glassKey, trigger: openings)
            .accessibilityLabel(event.name)
            .accessibilityValue(TodayFormat.cardDetail(event, now: now))
            .accessibilityHint("Opens the event")
            PublicTick(claimed: event.isClaimed, label: "\(event.name) claimed", action: tick)
                .frame(width: 40, height: 40)
                .padding(EdgeInsets(top: 0, leading: 0, bottom: 12, trailing: 10))
        }
    }

    static let surface = PublicSurface(shape: .rounded(PublicRadius.banner),
                                       paints: [.vertical([(0x2C2E32FF, 0), (0x232528FF, 0.46), (0x1C1D20FF, 1)])],
                                       shadows: [.inset(0, 1, 0, 0, 0xFFFFFF33), .inset(0, 0, 0, 1, 0xFFFFFF14),
                                                 .outer(0, 0, 0, 1, 0x000000FF)])
}

/// Area Patrol drops discs, so it points to Agents' disc picks.
private struct TodayDoubleDropCard: View {
    let drop: TodayBoard.DoubleDropCard
    @State private var openings = 0
    @Environment(PublicStation.self) private var station
    @Environment(\.openURL) private var openURL
    @Environment(\.publicLinkScheme) private var linkScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("2×").publicText(Self.figure)
                Text(TodayFormat.doubleDropName(drop.drop)).publicText(PublicType.rowTitle).lineLimit(1)
                Text("Drops doubled · \(TodayFormat.left(drop.ends.timeIntervalSince(station.inputs.now))) left")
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
        .publicSurface(.slab())
    }

    static let figure = PublicTextStyle(30, .bold, expanded: true, tracking: -0.02, tabular: true, maxScale: 1.2)
}

private struct TodayCodesSlab: View {
    let card: TodayCodesCard
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var copied = false
    @State private var openings = 0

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
        .publicSurface(.slab())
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
                .sensoryFeedback(PublicHaptics.glassKey, trigger: copied) { _, now in now }
                .task(id: copied) {
                    guard copied else { return }
                    try? await Task.sleep(for: .seconds(1.5))
                    copied = false
                }
                .transition(.opacity)
            } else {
                LitKey("Copy codes", compact: true, fillsWidth: true) {
                    openings += 1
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
        Task {
            for code in codes {
                await station.redeem(code)
                switch station.inputs.redemption(of: code).phase {
                case .rateLimited, .captchaRequired, .sessionExpired, .failed: return
                default: continue
                }
            }
        }
    }
}
