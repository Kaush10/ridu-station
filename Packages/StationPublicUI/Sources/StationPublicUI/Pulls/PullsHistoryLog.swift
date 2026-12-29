import StationCore
import StationDesignKit
import SwiftUI

/// Every saved pull on a channel by day, with the pity it landed on.
struct PullsLogPage: View {
    @State private var channel: SignalChannel
    @State private var filter = PullsLog.Filter()
    @State private var memo = PullsLog.Memo()
    @Environment(PublicStation.self) private var station

    init(channel: SignalChannel) {
        _channel = State(initialValue: channel)
    }

    var body: some View {
        let filtered = memo.filtered(for: station.inputs, channel: channel, filter: filter)
        let log = filtered.log
        let days = filtered.days
        let shown = filtered.shown
        let total = log.board.totalPulls
        let format = PullsFormat(region: station.inputs.region)
        PullsHistoryScreen(title: "Pull log",
                           subtitle: "\(PullsFormat.number(shown)) of \(PullsFormat.number(total)) pulls") {
            filters(log).padding(.bottom, 6)
            if days.isEmpty {
                empty(total: total)
            } else {
                ForEach(days) { day in
                    header(day, showsPity: day.id == days.first?.id)
                    ForEach(day.entries) { entry in
                        StationHairline()
                        row(entry, log: log, format: format)
                    }
                }
            }
        }
        #if os(iOS)
        .searchable(text: $filter.query, placement: .navigationBarDrawer(displayMode: .always), prompt: prompt)
        #else
        .searchable(text: $filter.query, prompt: prompt)
        #endif
        .autocorrectionDisabled()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu(channel.pullsTitle) {
                    Picker("Channel", selection: $channel) {
                        ForEach(SignalChannel.importOrder, id: \.self) { Text($0.pullsTitle).tag($0) }
                    }
                }
                .accessibilityLabel("Channel, \(channel.pullsTitle)")
            }
        }
        .onChange(of: channel) { filter.kind = nil }
        .sensoryFeedback(PublicHaptics.segment, trigger: channel)
    }

    private var prompt: String {
        channel == .bangboo ? "Search Bangboo and W-Engines" : "Search Agents and W-Engines"
    }

    private func filters(_ log: PullsLog) -> some View {
        HStack(spacing: 6) {
            ForEach([Rarity.s, .a, .b], id: \.self) { rank in
                let on = filter.ranks.contains(rank)
                Button {
                    if on { filter.ranks.remove(rank) } else { filter.ranks.insert(rank) }
                } label: {
                    HStack(spacing: 6) {
                        PublicRankChip(rank.rawValue, color: rank.pullsColor).opacity(on ? 1 : 0.45)
                        Text(PullsFormat.number(log.counts[rank] ?? 0))
                    }
                }
                .buttonStyle(PullsRankKeyStyle(isOn: on))
                .accessibilityLabel("\(rank.rawValue)-rank, \(log.counts[rank] ?? 0) pulls")
                .accessibilityValue(on ? "Shown" : "Hidden")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            if log.kinds.count > 1 { kindMenu(log) }
        }
    }

    private func kindMenu(_ log: PullsLog) -> some View {
        Menu {
            Picker("Type", selection: $filter.kind) {
                Text("Any type").tag(PullItemKind?.none)
                ForEach(PullItemKind.allCases.filter(log.kinds.contains), id: \.self) { kind in
                    Text(kind.pullsTitle).tag(PullItemKind?.some(kind))
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(filter.kind?.pullsTitle ?? "Any type")
                Image(systemName: "chevron.up.chevron.down").fixedPublicFont(.symbol(10, .semibold))
            }
        }
        .menuStyle(.button)
        .buttonStyle(PullsRankKeyStyle.key)
        .accessibilityLabel("Type, \(filter.kind?.pullsTitle ?? "any")")
    }

    private func header(_ day: PullsLog.Day, showsPity: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(day.title).publicText(PublicType.tileName, color: PublicColor.figureDim)
            Text("\(PullsFormat.number(day.pulls)) \(day.pulls == 1 ? "pull" : "pulls")").publicText(PullsStyle.detail)
            Spacer(minLength: 0)
            if showsPity { Text("Pity").publicText(PullsStyle.detail).accessibilityHidden(true) }
        }
        .padding(EdgeInsets(top: 14, leading: 4, bottom: 6, trailing: 4))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private func row(_ entry: PullsLog.Entry, log: PullsLog, format: PullsFormat) -> some View {
        if let pull = entry.sRank {
            NavigationLink {
                PullsArrivalPage(pull: pull, channel: log.board.channel, model: log.board.model,
                                 expected: log.board.expected)
            } label: {
                PullsLogRow(entry: entry, format: format)
            }
            .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
        } else {
            PullsLogRow(entry: entry, format: format)
        }
    }

    private func empty(total: Int) -> some View {
        VStack(spacing: 14) {
            Text(total == 0 ? "No \(channel.pullsTitle) pulls saved" : "No pulls match")
                .publicText(PullsHistoryStyle.rowTitle)
            if total > 0 {
                Button("Show all pulls") { filter = PullsLog.Filter(ranks: [.s, .a, .b]) }
                    .buttonStyle(.publicKey(.metal))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
    }
}

private struct PullsLogRow: View {
    let entry: PullsLog.Entry
    let format: PullsFormat

    var body: some View {
        let detail = ["\(entry.face.kind.pullsTitle)", format.time(entry.time), entry.sRank?.outcome]
            .compactMap(\.self).joined(separator: " · ")
        HStack(spacing: 12) {
            PublicRankChip(entry.rarity.rawValue, color: entry.rarity.pullsColor)
            PullsFace(face: entry.face, size: 38)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.face.name).publicText(PullsHistoryStyle.rowTitle).publicLineLimit()
                Text(detail).publicText(PullsStyle.detail).publicLineLimit()
            }
            Spacer(minLength: 8)
            PublicFigure(entry.pityFigure, style: PullsHistoryStyle.logPity,
                         color: !entry.isPityExact ? PublicColor.muted : entry.sRank == nil ? PublicColor.figureDim : nil)
        }
        .padding(EdgeInsets(top: 6, leading: 4, bottom: 6, trailing: 4))
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(entry.face.name), \(entry.rarity.rawValue)-rank")
        .accessibilityValue(entry.hasGap ? "\(detail), pity unknown" : "\(detail), pity \(entry.isPityExact ? "" : "at least ")\(entry.pity)")
    }
}

/// A rank filter: a raised graphite key while its pulls are listed, pressed into the surface while they're hidden.
private struct PullsRankKeyStyle: ButtonStyle {
    let isOn: Bool

    static let key = PublicKeyStyle(kind: .metal, height: PublicMetric.key, label: PullsHistoryStyle.filter, padding: 8)

    func makeBody(configuration: Configuration) -> some View {
        if isOn {
            Self.key.makeBody(configuration: configuration)
        } else {
            configuration.label
                .publicText(PullsHistoryStyle.filter, color: PublicColor.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity)
                .frame(height: PublicMetric.key)
                .publicSurface(.well(radius: PublicRadius.instrument))
                .contentShape(.rect)
                .publicPressed(configuration.isPressed)
                .sensoryFeedback(trigger: configuration.isPressed) { _, down in down ? PublicHaptics.metalKey : nil }
        }
    }
}

private extension Rarity {
    var pullsColor: Color {
        switch self {
        case .s: PublicColor.rankS
        case .a: PublicColor.rankA
        case .b, .unknown: PublicColor.detail
        }
    }
}
