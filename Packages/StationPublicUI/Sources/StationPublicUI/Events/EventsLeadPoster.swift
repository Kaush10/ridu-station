import StationCore
import StationDesignKit
import SwiftUI

struct EventsLeadPosterCard: View {
    let event: PublicEventRow
    let board: EventsBoard
    let now: Date
    let format: EventsFormat
    let catalog: PublicCatalog
    let companion: PublicCompanionState
    let remoteArt: Bool
    var onOpen: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    private var claimTotal: Int { board.toClaim.count + board.claimed.count }

    var body: some View {
        Button(action: onOpen) {
            VStack(spacing: 0) {
                artScreen
                infoSection
            }
            .clipShape(.rect(cornerRadius: 26, style: .continuous))
            .publicSurface(EventsStyle.leadPosterSlab)
        }
        .buttonStyle(EventsPressStyle(feel: PublicHaptics.metalKey))
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the featured event")
    }

    private var artScreen: some View {
        let art = EventsArt(event, catalog: catalog, companion: companion, fallbackCover: board.versionCover)
        return ZStack(alignment: .bottomLeading) {
            EventsScreenArt(art: art, radius: 0, depth: .hero, focus: UnitPoint(x: 0.72, y: 0.15), remoteArt: remoteArt)
                .frame(maxWidth: .infinity)
                .frame(height: 236)
            LinearGradient(colors: [EventsStyle.scrimDark.opacity(0), EventsStyle.scrimDark.opacity(0.7)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 96)
                .allowsHitTesting(false)
            Text(kicker)
                .publicText(EventsStyle.posterKicker)
                .publicGlow(PublicColor.black.opacity(0.8), radius: 3, y: 1)
                .padding(.leading, 16)
                .padding(.bottom, 14)
                .lineLimit(1)
        }
        .frame(height: 236)
        .clipped()
    }

    private var infoSection: some View {
        let left = EventsFormat.remaining(event.ends.timeIntervalSince(now))
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(event.name)
                        .publicText(EventsStyle.posterTitle)
                        .publicLineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text("Ends \(format.weekdayDay(event.ends)) · \(format.time(event.ends))")
                        .publicText(PublicType.detail)
                        .publicLineLimit()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                PublicFigure(left.value, unit: left.unit, style: EventsStyle.posterFigure,
                             unitStyle: EventsStyle.posterUnit, color: event.isUrgent ? PublicColor.amber : nil)
                    .frame(minWidth: 56, alignment: .trailing)
            }
            let footLayout = typeSize.publicStacks ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                                                   : AnyLayout(HStackLayout(spacing: 8))
            footLayout {
                if let pill = rewardPillLabel {
                    Text(pill)
                        .publicText(EventsStyle.pillLabel)
                        .publicLineLimit()
                        .padding(.leading, 10)
                        .padding(.trailing, 11)
                        .padding(.vertical, 4)
                        .frame(minHeight: 28)
                        .publicSurface(EventsStyle.rewardPill)
                }
                if !typeSize.publicStacks { Spacer(minLength: 8) }
                statusLamps
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(EdgeInsets(top: 14, leading: 16, bottom: 16, trailing: 16))
    }

    @ViewBuilder private var statusLamps: some View {
        if claimTotal > 0 {
            let shownCount = min(4, claimTotal)
            let lit = min(shownCount, Int((Double(board.claimed.count) / Double(claimTotal) * Double(shownCount)).rounded(.down)))
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    ForEach(0..<shownCount, id: \.self) { index in
                        let state: EventsStatusLampSquare.State = if index < lit {
                            .done
                        } else if index == lit && !board.allClaimed {
                            .armed
                        } else {
                            .off
                        }
                        EventsStatusLampSquare(state: state, size: 14)
                    }
                }
                Text("\(board.claimed.count) of \(claimTotal)")
                    .publicText(PublicType.legend, color: PublicColor.detail)
                    .contentTransition(.numericText())
            }
        }
    }

    private var kicker: String {
        if let version = board.version {
            return "FLAGSHIP · VERSION \(version.number)"
        }
        return "FLAGSHIP EVENT"
    }

    private var rewardPillLabel: String? {
        guard let lead = event.leadReward else { return nil }
        if catalog.bangboos.contains(where: { $0.name.caseInsensitiveCompare(lead) == .orderedSame }) {
            return "\(lead) · Bangboo"
        }
        return lead
    }
}

struct EventsAllCaughtUpSlab: View {
    let board: EventsBoard
    let now: Date
    let format: EventsFormat
    let companion: PublicCompanionState
    let remoteArt: Bool
    var onSelectNextUp: (EventsBoard.NextUpItem) -> Void
    var onShowClaimed: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    private var hasSticker: Bool {
        remoteArt && companion.stickerURL(for: .allCaughtUp) != nil
    }

    private var subtitle: String {
        let claimedPart = "\(board.claimed.count) of \(board.claimed.count) claimed"
        if board.codes.waiting.isEmpty, !board.codes.redeemed.isEmpty {
            let count = board.codes.redeemed.count
            return "\(claimedPart) · \(count) \(count == 1 ? "code" : "codes") in Mail"
        }
        if !board.codes.waiting.isEmpty {
            let count = board.codes.waiting.count
            return "\(claimedPart) · \(count) new \(count == 1 ? "code" : "codes")"
        }
        return claimedPart
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Button(action: onShowClaimed) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 4) {
                        ForEach(0..<min(8, max(1, board.claimed.count)), id: \.self) { _ in
                            EventsStatusLampSquare(state: .done, size: 16)
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("All caught up")
                            .publicText(EventsStyle.allClearTitle)
                        Text(subtitle)
                            .publicText(EventsStyle.allClearSubtitle)
                            .publicLineLimit(2)
                    }
                }
                .padding(.trailing, hasSticker ? 110 : 0)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows claimed events")

            if !board.nextUp.isEmpty {
                EventsHairline(color: EventsStyle.separator)
                VStack(alignment: .leading, spacing: 12) {
                    Text("NEXT UP")
                        .publicText(EventsStyle.nextUpKicker)
                    ForEach(board.nextUp) { item in
                        Button { onSelectNextUp(item) } label: {
                            let layout = typeSize.publicStacks
                                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
                            layout {
                                Text(item.title)
                                    .publicText(PublicType.rowTitle)
                                    .publicLineLimit()
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(whenLabel(for: item))
                                    .publicText(PublicType.detail)
                                    .publicLineLimit()
                                    .frame(minWidth: 96, alignment: typeSize.publicStacks ? .leading : .trailing)
                            }
                            .frame(minHeight: PublicMetric.tap)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(EdgeInsets(top: 20, leading: 18, bottom: 18, trailing: 18))
        .publicSurface(EventsStyle.leadPosterSlab)
        .overlay(alignment: .topTrailing) {
            RiduStrollStickerView(role: .allCaughtUp, size: 112, companion: companion, remoteArt: remoteArt)
                .offset(x: -8, y: -44)
        }
    }

    private func whenLabel(for item: EventsBoard.NextUpItem) -> String {
        if item.isTomorrowReset {
            if format.startOfDay(item.at) == format.startOfDay(now) {
                return "Today \(format.time(item.at))"
            }
            return "Tomorrow \(format.time(item.at))"
        }
        return format.weekdayDay(item.at)
    }
}
