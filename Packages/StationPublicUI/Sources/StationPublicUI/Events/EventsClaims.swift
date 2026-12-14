import StationCore
import StationDesignKit
import SwiftUI

struct EventsClaimSection: View {
    let board: EventsBoard
    let now: Date
    let format: EventsFormat
    let catalog: PublicCatalog
    var companion: PublicCompanionState = PublicCompanionState()
    var remoteArt = true
    /// The events feed has not landed yet: the empty slab reads as loading, not as nothing to claim.
    var feedPending = false
    var onOpen: (PublicEventRow) -> Void
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var landing: [String: Task<Void, Never>] = [:]
    @State private var foldOpen = false

    private var total: Int { board.toClaim.count + board.claimed.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            EventsSectionHeader(title: "To claim", count: board.allClaimed || total == 0 ? nil : "\(board.toClaim.count) of \(total)")
            if board.allClaimed, !foldOpen {
                EventsCalmStack(board: board, format: format, catalog: catalog, companion: companion, remoteArt: remoteArt) {
                    unfold(true)
                }
                .transition(.opacity)
            } else if total == 0 {
                PublicSlab(padding: EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16)) {
                    HStack(spacing: 8) {
                        if feedPending { PublicLoadingIndicator("Loading events").accessibilityHidden(true) }
                        Text(feedPending ? "Loading events…"
                             : board.nextOpening.map { "Nothing to claim · next opens \(format.weekdayDay($0.starts))" } ?? "Nothing to claim")
                            .publicText(PublicTextStyle(15, color: PublicColor.detail))
                            .contentTransition(.opacity)
                    }
                    .padding(.vertical, 8)
                    .frame(minHeight: 52)
                    .animation(PublicMotion.headFade, value: feedPending)
                }
            } else {
                list.transition(.opacity)
            }
        }
        .padding(.horizontal, PublicMetric.gutter)
        .animation(PublicMotion.unlessReduced(PublicMotion.unfold, reduceMotion), value: board.toClaim.map(\.id))
        .sensoryFeedback(PublicHaptics.selection, trigger: foldOpen)
    }

    private var list: some View {
        VStack(spacing: 0) {
            ForEach(Array(board.toClaim.enumerated()), id: \.element.id) { index, row in
                if index > 0 { EventsHairline(color: EventsStyle.separator) }
                EventsClaimRow(row: row, now: now, format: format,
                               art: EventsArt(row, catalog: catalog, companion: companion),
                               remoteArt: remoteArt,
                               claimed: landing[row.id] != nil, onOpen: { onOpen(row) }, onTick: { tick(row) })
                    .transition(.opacity)
            }
            if !board.claimed.isEmpty {
                EventsClaimedFold(rows: board.claimed, now: now, format: format, catalog: catalog,
                                  companion: companion, remoteArt: remoteArt, open: foldOpen,
                                  onToggle: { unfold(!foldOpen) }, onOpen: onOpen,
                                  onUntick: { row in Task { await station.setClaimed(false, eventID: row.id) } })
            }
        }
        .clipShape(.rect(cornerRadius: PublicRadius.slab, style: .continuous))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            PublicSlabBacking(cornerRadius: PublicRadius.slab)
                .transition(.identity)
        }
    }

    private func unfold(_ open: Bool) {
        withAnimation(PublicMotion.unlessReduced(PublicMotion.unfold, reduceMotion)) { foldOpen = open }
    }

    private func tick(_ row: PublicEventRow) {
        if let pending = landing.removeValue(forKey: row.id) {
            pending.cancel()
            return
        }
        landing[row.id] = Task { [uid = station.inputs.uid] in
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            await station.setClaimed(true, eventID: row.id, for: uid)
            landing[row.id] = nil
        }
    }
}

struct EventsClaimRow: View {
    let row: PublicEventRow
    let now: Date
    let format: EventsFormat
    let art: EventsArt
    var remoteArt = true
    var claimed: Bool
    var onOpen: () -> Void
    var onTick: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var settling = false

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onOpen) {
                HStack(spacing: 12) {
                    EventsScreenArt(art: art, radius: 11, remoteArt: remoteArt)
                        .frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(row.name).publicText(PublicType.rowTitle).publicLineLimit()
                        detail.publicLineLimit()
                        if typeSize.publicStacks { figure }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if !typeSize.publicStacks { figure }
                }
                .padding(.leading, 12)
                .padding(.vertical, 8)
                .frame(minHeight: 66)
            }
            .buttonStyle(EventsRowStyle())
            .accessibilityHint("Opens the event")
            PublicTick(claimed: claimed || row.isClaimed, label: row.name, action: onTick)
                .scaleEffect(settling ? 0.88 : 1)
                .frame(width: 36)
                .padding(.leading, 10)
                .padding(.trailing, 8)
        }
        .onChange(of: claimed) { _, claimed in land(claimed) }
    }

    private func land(_ claimed: Bool) {
        guard claimed, !reduceMotion else { return }
        withAnimation(PublicMotion.press) { settling = true } completion: {
            withAnimation(PublicMotion.land) { settling = false }
        }
    }

    private var detail: some View {
        let words = format.claimDetail(row)
        let ends = Text(words.ends)
        return Text("\(Text(words.lead))\(row.isUrgent ? ends.foregroundStyle(PublicColor.amber).fontWeight(.semibold) : ends)")
            .publicText(PublicType.detail)
    }

    @ViewBuilder private var figure: some View {
        let left = EventsFormat.remaining(row.ends.timeIntervalSince(now))
        let figure = PublicFigure(left.value, unit: left.unit, style: EventsStyle.rowFigure, unitStyle: EventsStyle.rowUnit,
                                  color: row.isUrgent ? PublicColor.amber : nil)
        if row.isUrgent {
            figure.publicGlow(Color(rgba: 0xFFB40066), radius: 4).eventsFigureColumn(40)
        } else {
            figure.eventsFigureColumn(36)
        }
    }
}

struct EventsClaimedFold: View {
    let rows: [PublicEventRow]
    let now: Date
    let format: EventsFormat
    let catalog: PublicCatalog
    var companion: PublicCompanionState = PublicCompanionState()
    var remoteArt = true
    let open: Bool
    var onToggle: () -> Void
    var onOpen: (PublicEventRow) -> Void
    var onUntick: (PublicEventRow) -> Void

    var body: some View {
        VStack(spacing: 0) {
            EventsHairline(color: EventsStyle.separator)
            Button(action: onToggle) {
                HStack(spacing: 10) {
                    EventsCheckDot(size: 18)
                    Text("\(rows.count) claimed")
                        .publicText(PublicTextStyle(13, color: PublicColor.detail))
                        .contentTransition(.numericText())
                    Spacer(minLength: 8)
                    EventsCaret(open: open)
                }
                .padding(.leading, 16)
                .padding(.trailing, 18)
                .padding(.vertical, 8)
                .frame(minHeight: 46)
                .contentShape(Rectangle())
            }
            .buttonStyle(EventsRowStyle())
            .accessibilityLabel("\(rows.count) claimed")
            .accessibilityValue(open ? "Expanded" : "Collapsed")
            if open {
                LazyVStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        VStack(spacing: 0) {
                            if index > 0 { EventsHairline(leading: 66, color: EventsStyle.hairline) }
                            EventsClaimRow(row: row, now: now, format: format,
                                           art: EventsArt(row, catalog: catalog, companion: companion),
                                           remoteArt: remoteArt,
                                           claimed: true, onOpen: { onOpen(row) }, onTick: { onUntick(row) })
                                .opacity(0.8)
                        }
                    }
                }
                .transition(.opacity)
            }
        }
        .background(EventsStyle.foldTint)
    }
}

struct EventsArtStack: View {
    let arts: [EventsArt]
    let size: CGFloat
    let radius: CGFloat
    let overlap: CGFloat
    let ring: CGFloat
    let ringColor: Color
    var remoteArt = true

    var body: some View {
        HStack(spacing: -overlap) {
            ForEach(Array(arts.enumerated()), id: \.offset) { index, art in
                EventsScreenArt(art: art, radius: radius, remoteArt: remoteArt)
                    .frame(width: size, height: size)
                    .background { RoundedRectangle(cornerRadius: radius + ring).fill(ringColor).padding(-ring) }
                    .zIndex(Double(index))
            }
        }
        .accessibilityHidden(true)
    }
}

struct EventsCalmStack: View {
    let board: EventsBoard
    let format: EventsFormat
    let catalog: PublicCatalog
    var companion: PublicCompanionState = PublicCompanionState()
    var remoteArt = true
    var onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 12) {
                EventsArtStack(arts: board.claimed.prefix(3).map { EventsArt($0, catalog: catalog, companion: companion) },
                               size: 34, radius: 9, overlap: 12, ring: 2, ringColor: PublicColor.bezel, remoteArt: remoteArt)
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(board.claimed.count) claimed").publicText(EventsStyle.calmTitle).contentTransition(.numericText())
                    if let next = board.nextOpening {
                        Text(format.nextOpens(next))
                            .publicText(PublicType.detail)
                            .publicLineLimit()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                PublicTickFace(.claimed)
            }
            .padding(.leading, 14)
            .padding(.trailing, 18)
            .padding(.vertical, 10)
            .frame(minHeight: 76)
            .publicSurface(.slab())
            .contentShape(.rect(cornerRadius: PublicRadius.slab))
        }
        .buttonStyle(EventsRowStyle())
        .padding(.bottom, 14)
        .background(alignment: .bottom) {
            ZStack(alignment: .bottom) {
                PublicSurface(shape: .corners(0, 0, 18, 18), paints: [.vertical([(0x1E1F22FF, 0), (0x18191CFF, 1)])],
                              shadows: [.inset(0, -1, 0, 0, 0xFFFFFF0F), .outer(0, 0, 0, 1, 0x000000FF)])
                    .equatable()
                    .frame(height: 30)
                    .padding(.horizontal, 20)
                PublicSurface(shape: .corners(0, 0, 20, 20), paints: [.vertical([(0x232528FF, 0), (0x1C1D20FF, 1)])],
                              shadows: [.inset(0, -1, 0, 0, 0xFFFFFF14), .outer(0, 0, 0, 1, 0x000000FF)])
                    .equatable()
                    .frame(height: 30)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 7)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows what you claimed")
    }
}
