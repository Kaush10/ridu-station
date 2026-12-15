import StationCore
import StationDesignKit
import SwiftUI

struct PullsHistoryPage: View {
    @Binding var channel: SignalChannel
    let importHistory: () -> Void
    @State private var picks = 0
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let board = PullsHistoryBoard(station.inputs, channel: channel, receipt: station.pullSyncReceipt)
        if board.isArchiveEmpty {
            PullsHistoryEmpty(importHistory: importHistory)
        } else {
            VStack(alignment: .leading, spacing: 16) {
                heading(board).padding(.top, 10)
                picker
                if board.isEmpty {
                    PullsHistoryNote(title: "No \(channel.pullsTitle) pulls saved",
                                     lines: ["Pulls you make on this channel appear after your next import."])
                } else {
                    overview(board)
                    if board.sRanks.isEmpty { coverage(board) } else { recent(board) }
                    logLink(board)
                }
            }
        }
    }

    private func heading(_ board: PullsHistoryBoard) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Your pulls").publicText(PullsHistoryStyle.title).accessibilityAddTraits(.isHeader)
                Text(board.status).publicText(PullsStyle.detail)
                if let confirmation = board.confirmation {
                    Label(confirmation, systemImage: "checkmark.circle")
                        .publicText(PullsStyle.detail, color: PublicColor.liveGreen)
                        .accessibilityIdentifier("pulls-sync-saved")
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Import", systemImage: "square.and.arrow.down", action: importHistory)
                .buttonStyle(PublicKeyStyle(kind: .metal, height: PublicMetric.key, label: PublicType.keyLabel,
                                            padding: 16, fillsWidth: false))
                .fixedSize()
                .accessibilityHint("Opens Signal Search import")
        }
        .padding(.horizontal, 4)
    }

    private var picker: some View {
        Picker("Channel", selection: Binding(get: { channel }, set: { selection in
            guard selection != channel else { return }
            withAnimation(PublicMotion.reducedToFade(PublicMotion.channelSwitch, reduceMotion)) { channel = selection }
            picks += 1
        })) {
            ForEach(SignalChannel.importOrder, id: \.self) { channel in
                Text(channel.pullsTitle).tag(channel)
            }
        }
        .pickerStyle(.segmented)
        .sensoryFeedback(PublicHaptics.segment, trigger: picks)
    }

    private func overview(_ board: PullsHistoryBoard) -> some View {
        PullsHistoryHousing {
            PullsReadout(title: channel == .exclusive ? "Agent pity" : "\(channel.pullsTitle) pity",
                         figure: board.pityFigure, unit: " / \(board.model.hardPity)", lead: board.next.title,
                         leadColor: board.isPityExact ? PullsHistoryStyle.early : PullsHistoryStyle.late,
                         note: board.next.detail)
            PullsPityTrace(board).equatable()
        } totals: {
            HStack(alignment: .top, spacing: 8) {
                PullsTotal(figure: PullsFormat.number(board.totalPulls), title: "Pulls")
                PullsTotal(figure: "\(board.sRanks.count)", title: "S-ranks")
                if let record = board.record {
                    PullsTotal(figure: record.played > 0 ? "\(record.wins)" : "—",
                               unit: record.played > 0 ? " of \(record.played)" : nil, title: record.title)
                } else {
                    PullsTotal(figure: "\(board.model.hardPity)", title: "Hard pity")
                }
            }
            .padding(EdgeInsets(top: 12, leading: 8, bottom: 5, trailing: 8))
        }
    }

    private func recent(_ board: PullsHistoryBoard) -> some View {
        let rows = board.sRanks.prefix(2)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(rows.count == 1 ? "Recent S-rank" : "Recent S-ranks").publicText(PullsStyle.sectionTitle)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                NavigationLink {
                    PullsSRanksPage(channel: channel)
                } label: {
                    HStack(spacing: 5) {
                        Text(board.sRanks.count == 1 ? "Details" : "All \(board.sRanks.count)")
                            .publicText(PullsStyle.body, color: PublicColor.figureDim)
                        PullsChevron()
                    }
                    .frame(minWidth: PublicMetric.tap, minHeight: PublicMetric.tap, alignment: .trailing)
                    .contentShape(.rect)
                }
                .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
                .accessibilityLabel("All S-ranks on \(channel.pullsTitle)")
            }
            .padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(rows) { pull in
                    if pull.id != rows.first?.id { StationHairline(leading: 76) }
                    NavigationLink {
                        PullsArrivalPage(pull: pull, channel: channel, model: board.model, expected: board.expected)
                    } label: {
                        PullsRecentRow(pull: pull)
                    }
                    .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
                }
                if rows.count == 1, let only = rows.first, only.late == nil {
                    Text(only.lost || board.record == nil ? "The first streak is incomplete. Its starting pity is unknown."
                        : "The first streak is incomplete. Its starting pity and guarantee are unknown.")
                        .publicText(PullsStyle.detail)
                        .padding(EdgeInsets(top: 0, leading: 14, bottom: 14, trailing: 14))
                }
            }
            .publicSurface(.well(radius: PublicRadius.tile))
        }
    }

    private func coverage(_ board: PullsHistoryBoard) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            PullsSectionHeader("Coverage")
            PullsHistoryNote(title: "No S-rank saved yet", lines: [
                "At least \(board.pity) \(board.pity == 1 ? "pull" : "pulls") since your last S-rank.",
                "Earlier pulls may be missing. Scoring starts after your next S-rank.",
            ])
        }
    }

    private func logLink(_ board: PullsHistoryBoard) -> some View {
        NavigationLink {
            PullsLogPage(channel: channel)
        } label: {
            HStack(spacing: 8) {
                Text("Pull log")
                Spacer(minLength: 8)
                Text("\(PullsFormat.number(board.totalPulls)) \(board.totalPulls == 1 ? "pull" : "pulls")")
                    .publicText(PullsStyle.body, color: PublicColor.figureDim)
                PullsChevron()
            }
        }
        .buttonStyle(PublicKeyStyle(kind: .metal, height: 52, label: PullsHistoryStyle.rowTitle, padding: 18))
    }
}

struct PullsHistoryNote: View {
    let title: String
    let lines: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).publicText(PullsHistoryStyle.rowTitle)
            ForEach(lines, id: \.self) { Text($0).publicText(PullsHistoryStyle.status) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .publicSurface(.well(radius: PublicRadius.tile))
        .accessibilityElement(children: .combine)
    }
}

private struct PullsRecentRow: View {
    let pull: PullsHistoryBoard.SRank

    var body: some View {
        HStack(spacing: 12) {
            PullsFace(face: pull.face, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(pull.face.name).publicText(PullsHistoryStyle.rowTitle).publicLineLimit()
                Text("\(pull.outcome) · \(pull.day)").publicText(PullsStyle.detail).publicLineLimit()
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 1) {
                PublicFigure(pull.figure, style: PullsHistoryStyle.stat,
                             color: pull.late == nil ? PublicColor.figureDim : nil)
                if let lead = pull.shortLead {
                    Text(lead).publicText(PullsStyle.detail, color: PullsHistoryStyle.lead(pull.late))
                }
            }
        }
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 16))
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(pull.face.name), \(pull.day)")
        .accessibilityValue("\(pull.outcome), pull \(pull.figure). \(pull.lead)")
    }
}
