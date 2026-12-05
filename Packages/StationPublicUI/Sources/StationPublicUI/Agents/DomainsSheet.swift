import StationCore
import StationDesignKit
import SwiftUI

struct DomainsSheet: View {
    @State private var scope: DomainsBoard.Scope?
    @State private var showsAll = false
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let board = DomainsBoard(station.inputs, scope: scope)
        PublicSheet("Area Patrol", size: .full) {
            HStack(spacing: 8) {
                Button { scope = .starred } label: {
                    Label(board.starred.isEmpty ? "Starred · 0" : "Starred", systemImage: "star.fill")
                }
                .buttonStyle(.publicKey(board.scope == .starred ? .lit : .metal, compact: true))
                .disabled(board.starred.isEmpty)
                if board.scope == .starred {
                    HStack(spacing: 6) {
                        ForEach(board.starred.prefix(3)) { agent in
                            AgentsPortrait(name: agent.name, art: agent.art, attribute: agent.attribute, radius: 17,
                                           depth: .strip, monogram: 12)
                                .frame(width: 34, height: 34)
                                .clipShape(Circle())
                        }
                    }
                    .transition(.opacity)
                }
                Button("Lv 60 · \(board.atSixty.count)") { scope = .sixty }
                    .buttonStyle(.publicKey(board.scope == .sixty ? .lit : .metal, compact: true))
                Spacer(minLength: 0)
            }
            if board.starred.isEmpty {
                Text("No starred agents yet, so domains rank against your \(board.atSixty.count) agents at Lv 60.")
                    .publicText(DomainsStyle.note)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
            if let ends = board.doubleDropEnds {
                let left = EventsFormat.remaining(ends.timeIntervalSince(station.inputs.now))
                HStack(spacing: 6) {
                    Circle().fill(PublicColor.lampGreen).frame(width: 6, height: 6)
                        .shadow(color: PublicColor.lampGreen.opacity(0.6), radius: 3)
                    Text("Area Patrol double drops · \(left.value) \(left.unit) left").publicText(DomainsStyle.live)
                }
                .padding(.horizontal, 4)
            }
            ForEach(Array(board.domains.enumerated()), id: \.element.id) { index, domain in
                DomainCard(domain: domain, catalog: station.inputs.catalog, scope: board.scope, expanded: index == 0)
            }
            if board.domains.isEmpty {
                Text(board.scoped.isEmpty ? "No agents at Lv 60 yet." : "No domain drops a 4-piece set these agents use.")
                    .publicText(DomainsStyle.note).padding(.horizontal, 4)
            }
            if !board.unsuited.isEmpty {
                Button {
                    showsAll.toggle()
                } label: {
                    HStack {
                        Text("\(board.unsuited.count) more stage\(board.unsuited.count == 1 ? "" : "s")")
                            .publicText(DomainsStyle.more)
                        Spacer()
                        Image(systemName: "chevron.right").publicText(DomainsStyle.chevron)
                            .rotationEffect(.degrees(showsAll ? 90 : 0))
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background { PublicSurface.metalKey(shape: .rounded(16)).equatable() }
                    .contentShape(.rect(cornerRadius: 16))
                }
                .buttonStyle(AgentsPressStyle())
                if showsAll {
                    ForEach(board.unsuited, id: \.name) { domain in
                        let catalogSets = station.inputs.catalog.discSets(in: DiscSet.CleanupDomain(rawValue: domain.name))
                        DomainRow(name: domain.name, sets: catalogSets.isEmpty ? domain.sets : catalogSets) {
                            Text("0 of \(board.scoped.count)").publicText(DomainsStyle.countDim)
                        }
                        .padding(14)
                        .background { BuildStyle.card.equatable() }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
            }
        }
        .animation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion), value: board.scope)
        .animation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion), value: showsAll)
        .task(id: station.inputs.uid) {
            if station.inputs.roster?.builtAgents.isEmpty ?? true {
                await station.readAgents()
            }
        }
    }
}

struct DomainCard: View {
    let domain: AgentsBoard.Domain
    let catalog: PublicCatalog
    let scope: DomainsBoard.Scope
    let expanded: Bool

    var body: some View {
        let catalogSets = catalog.discSets(in: DiscSet.CleanupDomain(rawValue: domain.name))
        let sets = catalogSets.isEmpty ? domain.sets : catalogSets
        VStack(spacing: 12) {
            DomainRow(name: domain.name, sets: sets) {
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(domain.suits.count) of \(domain.of)")
                        .publicText(expanded ? DomainsStyle.count : DomainsStyle.countDim)
                    Text(scope == .starred ? "starred" : "at Lv 60").publicText(DomainsStyle.countUnit)
                }
            }
            if expanded {
                VStack(spacing: 0) {
                    ForEach(Array(domain.suits.enumerated()), id: \.element.agent.id) { index, suit in
                        HStack(spacing: 10) {
                            AgentsPortrait(name: suit.agent.name, art: suit.agent.art, attribute: suit.agent.attribute,
                                           radius: 13, depth: .strip, monogram: 10)
                                .frame(width: 26, height: 26)
                                .clipShape(Circle())
                            Text(suit.agent.name).publicText(DomainsStyle.agent).frame(maxWidth: .infinity, alignment: .leading)
                            Text("4pc \(suit.set.name)").publicText(DomainsStyle.set).lineLimit(1)
                        }
                        .frame(minHeight: 42)
                        .overlay(alignment: .bottom) {
                            if index < domain.suits.count - 1 { HistoryStyle.hairline.frame(height: 1) }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.vertical, 2)
                .padding(.horizontal, 12)
                .background { HistoryStyle.well.equatable() }
            }
        }
        .padding(14)
        .background { BuildStyle.card.equatable() }
    }
}

struct DomainRow<Trailing: View>: View {
    let name: String
    let sets: [DiscSet]
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: -12) {
                ForEach(sets.prefix(2), id: \.id) { set in
                    AgentsDiscGlyph(set: set.name, size: 32)
                        .frame(width: 40, height: 40)
                        .background { HistoryStyle.glyphWell.equatable() }
                        .overlay { Circle().stroke(AgentsStyle.buildWellBottom, lineWidth: 2) }
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(name).publicText(DomainsStyle.name).lineLimit(1).minimumScaleFactor(0.85)
                Text(sets.map { $0.name.replacingOccurrences(of: " ", with: "\u{00A0}") }.joined(separator: " · "))
                    .publicText(DomainsStyle.sets).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Area Patrol · 60 Battery")
                    .publicText(DomainsStyle.stageTag)
                    .padding(.top, 1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .accessibilityElement(children: .combine)
    }
}

enum DomainsStyle {
    static let note = PublicTextStyle(13, color: PublicColor.detail)
    static let live = PublicTextStyle(13, color: PublicColor.figureDim)
    static let name = PublicTextStyle(17, .bold)
    static let stageTag = PublicTextStyle(11.5, .medium, color: PublicColor.muted, maxScale: 1.2)
    static let sets = PublicTextStyle(13, color: PublicColor.detail)
    static let count = PublicTextStyle(20, .bold, expanded: true, tabular: true, maxScale: 1.2)
    static let countDim = PublicTextStyle(20, .bold, expanded: true, tabular: true, color: PublicColor.detail, maxScale: 1.2)
    static let countUnit = PublicTextStyle(12, color: PublicColor.muted)
    static let agent = PublicTextStyle(15)
    static let set = PublicTextStyle(13, color: PublicColor.detail)
    static let more = PublicTextStyle(15, .medium)
    static let chevron = PublicTextStyle(13, .semibold, color: PublicColor.detail, maxScale: 1.2)
}
