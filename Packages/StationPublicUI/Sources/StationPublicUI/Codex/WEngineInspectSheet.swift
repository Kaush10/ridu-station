import StationCore
import StationDesignKit
import SwiftUI

struct WEngineInspectSheet: View {
    let engineID: Int?
    let engineName: String
    @State private var refinement = WEngineRefinement.r1
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let inputs = station.inputs
        let board = WEngineInspectBoard(inputs, id: engineID, name: engineName)
        let activePassive = board.passive(for: refinement)

        StationDrawer(.heroPeek) {
            if let savedAt = board.offlineSavedAt {
                StationOfflinePill(savedText: CodexFormat.savedTime(savedAt, timeZone: inputs.region.timeZone))
            }
            VStack(alignment: .leading, spacing: 14) {
                headerSlab(board)
                statsPlate(board)
            }
            .stationHero()
            refinementSection(board: board, passive: activePassive)
            equippedSection(board)
        }
        .task(id: "\(engineID ?? -1)|\(engineName)") {
            await station.loadWEngine(id: engineID, name: engineName)
        }
        .task(id: station.inputs.uid) {
            await loadRosterIfNeeded()
        }
    }

    private func loadRosterIfNeeded() async {
        if station.inputs.roster?.builtAgents.isEmpty ?? true {
            await station.readAgents()
        }
    }

    private func headerSlab(_ board: WEngineInspectBoard) -> some View {
        HStack(spacing: 14) {
            ZStack(alignment: .bottom) {
                AgentsPortrait(name: board.name, art: board.icon, radius: 18, depth: .card, monogram: 28)
                if let rarity = AgentsStyle.rarity(board.rarity) {
                    RarityLine(rarity)
                }
            }
            .frame(width: 72, height: 72)
            .clipShape(.rect(cornerRadius: 18))

            VStack(alignment: .leading, spacing: 6) {
                Text(board.name)
                    .publicText(CodexStyle.sectionTitle)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                PublicFlowLayout(spacing: 6, lineSpacing: 6) {
                    if let rarity = board.rarity {
                        CodexBadgeChip(label: "\(rarity.rawValue)-Rank",
                                       color: rarity == .s ? PublicColor.rankS : rarity == .a ? PublicColor.rankA : PublicColor.detail)
                    }
                    if let specialty = board.specialty {
                        CodexBadgeChip(label: specialty.rawValue)
                    }
                    if let signature = board.signatureAgentName {
                        CodexBadgeChip(label: "Sig · \(signature)", color: PublicColor.amber)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .publicSurface(.slab())
    }

    private func statsPlate(_ board: WEngineInspectBoard) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text("BASE ATK").publicText(CodexStyle.kicker)
                PublicFigure(board.baseATK.map(CodexFormat.baseATKRange) ?? "–", style: CodexStyle.statSmall)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .publicSurface(CodexStyle.searchWell)

            VStack(alignment: .leading, spacing: 4) {
                Text((board.secondaryStat?.name ?? "SECONDARY").uppercased())
                    .publicText(CodexStyle.kicker)
                    .lineLimit(1)
                let text = board.secondaryStat.map { CodexFormat.statRange($0.values, isPercent: $0.isPercent) } ?? "–"
                PublicFigure(text, style: CodexStyle.statSmall)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .publicSurface(CodexStyle.searchWell)
        }
        .padding(12)
        .publicSurface(.slab())
    }

    private func refinementSection(board: WEngineInspectBoard, passive: WEngineCodexEntry.Passive?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                ForEach(WEngineRefinement.allCases, id: \.self) { rank in
                    let selected = refinement == rank
                    Button("R\(rank.rawValue)") {
                        withAnimation(PublicMotion.unlessReduced(PublicMotion.light, reduceMotion)) {
                            refinement = rank
                        }
                    }
                    .buttonStyle(.publicKey(selected ? .lit : .metal, compact: true, fillsWidth: true))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("wEngine.refinement.r\(rank.rawValue)")
                }
            }
            .sensoryFeedback(PublicHaptics.selection, trigger: refinement)

            if let passive {
                let signalValues = passive.values.keys.sorted().compactMap { passive.values[$0] }.joined(separator: " · ")
                StructuredMechanicCard(
                    kicker: "Refinement R\(refinement.rawValue)",
                    title: board.passiveName ?? "W-Engine Effect",
                    signalText: signalValues.isEmpty ? nil : signalValues,
                    mechanic: passive.mechanic
                )
            } else if board.isLoading {
                HStack(spacing: 10) {
                    ProgressView().tint(PublicColor.detail)
                    Text("Loading W-Engine effect...").publicText(CodexStyle.detail)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .publicSurface(.slab())
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("PASSIVE EFFECT").publicText(CodexStyle.kicker)
                    Text("No cached refinement text for this W-Engine yet.").publicText(CodexStyle.detail)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .publicSurface(.slab())
            }
        }
    }

    private func equippedSection(_ board: WEngineInspectBoard) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("EQUIPPED BY").publicText(CodexStyle.kicker)
                Spacer(minLength: 8)
                Text("\(board.wearers.count)").publicText(CodexStyle.muted)
            }

            if board.wearers.isEmpty {
                Text("No synced agent currently equips this W-Engine.")
                    .publicText(CodexStyle.detail)
            } else {
                PublicFlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(board.wearers) { wearer in
                        HStack(spacing: 8) {
                            AgentsPortrait(name: wearer.name, art: wearer.art, attribute: wearer.attribute,
                                           radius: 13, depth: .strip, monogram: 10)
                                .frame(width: 26, height: 26)
                                .clipShape(Circle())
                            Text(wearer.name).publicText(CodexStyle.bodyStrong)
                            Text("R\(wearer.refinement)").publicText(CodexStyle.muted)
                        }
                        .padding(EdgeInsets(top: 5, leading: 6, bottom: 5, trailing: 10))
                        .publicSurface(CodexStyle.searchWell)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(.slab())
    }
}
