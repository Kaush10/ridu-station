import StationCore
import StationDesignKit
import SwiftUI

/// The ticks made on this screen, from the tap until their claim is saved.
@Observable final class EventsClaimLanding {
    /// Keep the last check visible until its row has folded away.
    private(set) var rows: [String: Task<Void, Never>] = [:]
    /// The ticks under way leave nothing else to claim, so catching up animates.
    var isFinishing = false
    /// A tick here claimed the last event. A feed, sync, undo or profile change never sets it.
    private(set) var hasFinished = false

    func tick(_ id: String, on station: PublicStation, after delay: Duration = .milliseconds(450)) {
        if let pending = rows.removeValue(forKey: id) {
            pending.cancel()
            isFinishing = false
            return
        }
        rows[id] = Task { [uid = station.inputs.uid] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            let finishes = leavesNothing(on: station, for: uid)
            isFinishing = finishes
            await station.setClaimed(true, eventID: id, for: uid)
            guard !Task.isCancelled else {
                // Unticked while the claim was saving.
                await station.setClaimed(false, eventID: id, for: uid)
                return
            }
            if station.inputs.uid == uid, station.eventsBoard.allClaimed {
                if finishes { hasFinished = true }
            } else {
                rows[id] = nil
                isFinishing = leavesNothing(on: station, for: uid)
            }
        }
    }

    private func leavesNothing(on station: PublicStation, for uid: GameUID?) -> Bool {
        let toClaim = station.eventsBoard.toClaim
        return station.inputs.uid == uid && !toClaim.isEmpty && toClaim.allSatisfy { rows[$0.id] != nil }
    }
}

struct EventsClaimSection: View {
    let board: EventsBoard
    let now: Date
    let format: EventsFormat
    let catalog: PublicCatalog
    var companion: PublicCompanionState = PublicCompanionState()
    var remoteArt = true
    /// The events feed has not landed yet: the empty slab reads as loading, not as nothing to claim.
    var feedPending = false
    let landing: EventsClaimLanding
    var onOpen: (PublicEventRow) -> Void
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var foldOpen = false

    private var total: Int { board.toClaim.count + board.claimed.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !board.allClaimed {
                EventsSectionHeader(title: "To claim", count: total == 0 ? nil : "\(board.toClaim.count) of \(total)")
                    .transition(.opacity)
            }
            if total == 0 {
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
        .onChange(of: landing.hasFinished) { _, finished in
            if finished && foldOpen { unfold(false) }
        }
        .sensoryFeedback(PublicHaptics.selection, trigger: foldOpen)
    }

    private var list: some View {
        VStack(spacing: 0) {
            ForEach(Array(board.toClaim.enumerated()), id: \.element.id) { index, row in
                if index > 0 { EventsHairline(color: EventsStyle.separator) }
                EventsClaimRow(row: row, now: now, format: format,
                               art: EventsArt(row, catalog: catalog, companion: companion),
                               remoteArt: remoteArt,
                               claimed: landing.rows[row.id] != nil, onOpen: { onOpen(row) },
                               onTick: { landing.tick(row.id, on: station) })
                    .transition(.opacity)
            }
            if !board.claimed.isEmpty {
                if !board.allClaimed { EventsHairline(color: EventsStyle.separator) }
                EventsClaimedFold(rows: board.claimed, allClaimed: board.allClaimed, now: now, format: format, catalog: catalog,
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
    let allClaimed: Bool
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
            Button(action: onToggle) {
                HStack(spacing: 10) {
                    EventsCheckDot(size: allClaimed ? 21 : 18)
                    if allClaimed {
                        Text("All events claimed").publicText(EventsStyle.groupTitle)
                        Spacer(minLength: 8)
                        Text("\(rows.count) of \(rows.count)").publicText(EventsStyle.groupCount)
                    } else {
                        Text("\(rows.count) claimed")
                            .publicText(PublicTextStyle(13, color: PublicColor.detail))
                            .contentTransition(.numericText())
                        Spacer(minLength: 8)
                    }
                    StationDisclosure(expanded: open).foregroundStyle(PublicColor.muted)
                }
                .padding(.leading, 16)
                .padding(.trailing, 18)
                .padding(.vertical, 8)
                .frame(minHeight: allClaimed ? 56 : 46)
                .contentShape(Rectangle())
            }
            .buttonStyle(EventsRowStyle())
            .accessibilityLabel(allClaimed ? "All \(rows.count) events claimed" : "\(rows.count) claimed")
            .accessibilityValue(open ? "Expanded" : "Collapsed")
            .accessibilityHint(open ? "Hides claimed events" : "Shows events so you can undo a claim")
            if open {
                if allClaimed { EventsHairline(color: EventsStyle.separator) }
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
