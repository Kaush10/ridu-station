import StationCore
import StationDesignKit
import SwiftUI

struct DomainsSheet: View {
    @State private var scope: DomainsBoard.Scope?
    @State private var expanded = Set<String>()
    @State private var collapsed = Set<String>()
    @State private var showsMore = false
    @State private var disclosures = 0
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let board = DomainsBoard(station.inputs, scope: scope ?? (AgentDrawerFixture.board == "04.13" ? .sixty : nil))
        StationDrawer(.workspace, spacing: 12) {
            AgentSheetKicker(text: "Area Patrol · 4pc by domain")
            HStack(spacing: 4) {
                scopeKey(.starred, board: board) { Label("Starred", systemImage: "star.fill") }
                    .disabled(board.starred.isEmpty)
                scopeKey(.sixty, board: board) { Text("Lv 60 · \(board.atSixty.count)") }
            }
            .padding(3)
            .publicSurface(.well(radius: 17))
            if let ends = board.doubleDropEnds {
                let remaining = EventsFormat.remaining(ends.timeIntervalSince(station.inputs.now))
                HStack(spacing: 6) {
                    AccountLamp(lamp: .green)
                    Text("Area Patrol double drops · \(remaining.value)\(remaining.unit) left").publicText(BuildStyle.small)
                }
                .padding(.horizontal, 4)
            }
            ForEach(board.domains.prefix(showsMore ? board.domains.count : 4)) { domain in
                let open = expanded.contains(domain.id)
                    || (board.domains.first?.id == domain.id && !collapsed.contains(domain.id))
                domainCard(domain, open: open)
            }
            let more = max(0, board.domains.count - 4) + board.unsuited.count
            if station.inputs.readingRoster {
                AgentReadingRow(label: "Reading agents for Area Patrol")
            } else if board.domains.isEmpty, let error = station.inputs.agentReads.buildsError {
                BuildReadErrorCard(error: error, isReading: station.inputs.agentReads.isReading, singleAgent: false,
                                   retry: { Task { await station.retryBuilds() } },
                                   present: { navigation.present($0, on: .agents) })
            } else if more > 0 {
                if showsMore {
                    ForEach(board.unsuited, id: \.name) { domain in
                        domainRow(name: domain.name, discs: domain.sets, count: 0, total: board.scoped.count, open: nil)
                            .padding(12)
                            .publicSurface(.well(radius: 20))
                    }
                }
                Button {
                    disclosures += 1
                    withAnimation(PublicMotion.unlessReduced(PublicMotion.unfold, reduceMotion)) { showsMore.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Text(showsMore ? "Fewer stages" : "\(more) more stages")
                            .publicText(PublicTextStyle(15, .medium, color: PublicColor.detail))
                        Image(systemName: showsMore ? "chevron.up" : "chevron.down")
                            .fixedPublicFont(.symbol(12, .semibold))
                            .foregroundStyle(PublicColor.muted)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(.rect)
                }
                .buttonStyle(AgentsPressStyle())
            }
            if board.domains.isEmpty, !station.inputs.readingRoster, station.inputs.agentReads.buildsError == nil {
                Text(board.scoped.isEmpty ? "No agents at Lv 60 yet." : "No domain drops a 4-piece set these agents use.")
                    .publicText(BuildStyle.body).padding(.horizontal, 4)
            }
        }
        .animation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion), value: board.scope)
        .sensoryFeedback(PublicHaptics.segment, trigger: scope)
        .sensoryFeedback(PublicHaptics.selection, trigger: disclosures)
        .task(id: station.inputs.uid) {
            if station.inputs.roster?.builtAgents.isEmpty ?? true { await station.readAgents() }
        }
    }

    private func scopeKey<Label: View>(_ option: DomainsBoard.Scope, board: DomainsBoard, @ViewBuilder label: () -> Label) -> some View {
        let active = option == board.scope
        return Button {
            guard !active else { return }
            scope = option
            expanded.removeAll()
            collapsed.removeAll()
            showsMore = false
        } label: {
            label()
                .publicText(PublicTextStyle(15, .semibold, tabular: true, color: active ? PublicColor.text : PublicColor.detail))
                .frame(maxWidth: .infinity, minHeight: 44)
                .background {
                    if active { Self.selectedScope.equatable() }
                }
                .contentShape(.rect)
        }
        .buttonStyle(AgentsPressStyle())
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private static let selectedScope = PublicSurface(
        shape: .rounded(14), paints: [.solid(Color(rgba: 0x3A3D44FF))],
        shadows: [.inset(0, 0, 0, 1, 0xFFFFFF14), .outer(0, 1, 2, 0, 0x00000066)]
    )

    private func domainCard(_ domain: AgentsBoard.Domain, open: Bool) -> some View {
        let sets = station.inputs.catalog.discSets(in: DiscSet.CleanupDomain(rawValue: domain.name))
        let discs = sets.isEmpty ? domain.sets : sets
        return VStack(spacing: 8) {
            Button {
                disclosures += 1
                withAnimation(PublicMotion.unlessReduced(PublicMotion.unfold, reduceMotion)) {
                    if open {
                        expanded.remove(domain.id)
                        collapsed.insert(domain.id)
                    } else {
                        expanded.insert(domain.id)
                        collapsed.remove(domain.id)
                    }
                }
            } label: {
                domainRow(name: domain.name, discs: discs, count: domain.suits.count, total: domain.of, open: open)
            }
            .buttonStyle(AgentsPressStyle())
            .accessibilityValue(open ? "Expanded" : "Collapsed")
            if open {
                VStack(spacing: 0) {
                    ForEach(domain.suits, id: \.agent.id) { suit in
                        Button {
                            navigation.presentBuild(of: suit.agent.id, on: .agents)
                        } label: {
                            HStack(spacing: 8) {
                                AgentSheetAvatar(agent: suit.agent, size: 28)
                                Text(suit.agent.name).publicText(BuildStyle.rowTitle).lineLimit(1)
                                if suit.agent.isStarred {
                                    Image(systemName: "star.fill").fixedPublicFont(.symbol(9)).foregroundStyle(PublicColor.amber)
                                }
                                Spacer(minLength: 5)
                                Text("4pc \(suit.set.name)").publicText(BuildStyle.small).lineLimit(1).minimumScaleFactor(0.75)
                            }
                            .frame(minHeight: 40)
                            .contentShape(.rect)
                        }
                        .buttonStyle(AgentsPressStyle(haptic: PublicHaptics.selection))
                        if suit.agent.id != domain.suits.last?.agent.id { AgentSheetStyle.hairline.frame(height: 1) }
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(12)
        .publicSurface(open ? AgentSheetStyle.frontSlab : AgentSheetStyle.card(18))
    }

    private func domainRow(name: String, discs: [DiscSet], count: Int, total: Int, open: Bool?) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: -9) {
                ForEach(discs.prefix(2), id: \.id) { set in
                    DiscFace(set: set, size: 34)
                }
            }
            .frame(width: 59, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(name).publicText(PublicTextStyle(14, .semibold, tracking: -0.01)).lineLimit(1).minimumScaleFactor(0.75)
                    Spacer(minLength: 4)
                    Text("\(count) \(Text("of \(total)").foregroundStyle(PublicColor.muted))")
                        .publicText(PublicTextStyle(15, .semibold, tabular: true))
                        .fixedSize(horizontal: true, vertical: false)
                }
                Text(discs.map(\.name).joined(separator: " · "))
                    .publicText(BuildStyle.small).lineLimit(1)
            }
            if let open {
                Image(systemName: open ? "chevron.up" : "chevron.down")
                    .fixedPublicFont(.symbol(12, .semibold))
                    .foregroundStyle(PublicColor.muted)
                    .frame(width: 14)
            }
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}
