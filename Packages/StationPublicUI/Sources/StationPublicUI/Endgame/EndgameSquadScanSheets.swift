import StationCore
import StationDesignKit
import SwiftUI

struct EndgameSquadWhySheet: View {
    let squad: EndgameSquadScanSquad

    var body: some View {
        StationDrawer(.fitted, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 9) {
                    EndgameSquadGradeLamp(grade: squad.grade, width: 16, height: 4)
                    Text(squad.grade.word)
                        .publicText(EndgameStyle.scanGradeWord)
                    Text("·  \(squad.boss.rackLabel)")
                        .publicText(EndgameStyle.detail, color: PublicColor.muted)
                        .lineLimit(1)
                }
                .frame(height: 20)

                Text("Why this squad fits")
                    .publicText(EndgameStyle.scanWhyTitle)
                    .accessibilityAddTraits(.isHeader)
            }
            .padding(.horizontal, 4)

            VStack(spacing: 0) {
                ForEach(Array(squad.whySentences.enumerated()), id: \.element.id) { index, sentence in
                    if index > 0 {
                        StationHairline(leading: 50)
                    }
                    reasonRow(sentence)
                }
            }
            .publicSurface(.drawerGroup())

            HStack(spacing: 8) {
                Image(systemName: "lock.fill")
                    .fixedPublicFont(.symbol(11, .medium))
                    .foregroundStyle(PublicColor.glassMuted)
                Text(footerText)
                    .publicText(EndgameStyle.detail, color: PublicColor.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 8)
            .accessibilityIdentifier("endgame.squadScan.whyFooter")
        }
        .accessibilityIdentifier("endgame.squadScan.whySheet")
    }

    private func reasonRow(_ sentence: EndgameSquadScanWhySentence) -> some View {
        HStack(alignment: .top, spacing: 12) {
            reasonIcon(sentence.icon)
                .frame(width: 22, height: 20)
            Text(attributedSentence(sentence))
                .publicText(EndgameStyle.scanWhyBody)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
        .padding(EdgeInsets(top: 14, leading: 14, bottom: 14, trailing: 16))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func reasonIcon(_ icon: EndgameSquadScanWhySentence.Icon) -> some View {
        switch icon {
        case .element(let attribute):
            EndgameAttributeGlyph(attribute: attribute, size: 16)
        case .rhythm:
            Image(systemName: "arrow.triangle.2.circlepath")
                .fixedPublicFont(.symbol(15, .semibold))
                .foregroundStyle(PublicColor.glassDetail)
        case .synergy:
            Image(systemName: "sparkles")
                .fixedPublicFont(.symbol(15, .semibold))
                .foregroundStyle(PublicColor.glassDetail)
        }
    }

    private func attributedSentence(_ sentence: EndgameSquadScanWhySentence) -> AttributedString {
        var lead = AttributedString(sentence.lead)
        lead.foregroundColor = PublicColor.text
        lead.inlinePresentationIntent = .stronglyEmphasized
        guard !sentence.detail.isEmpty else { return lead }
        var rest = AttributedString(" " + sentence.detail)
        rest.foregroundColor = PublicColor.glassDetail
        return lead + rest
    }

    private var footerText: String {
        let pinned = squad.pinnedNames
        guard !pinned.isEmpty else {
            return "No agent repeats across squads."
        }
        if pinned.count == 1 {
            return "\(pinned[0]) pinned here. No agent repeats."
        }
        return "\(pinned.joined(separator: " and ")) pinned here. No agent repeats."
    }
}

struct EndgameSquadCustomSheet: View {
    let availableBosses: [EndgameSquadScanBoss]
    let ownedAgents: [EndgameFace]
    let initialBosses: [EndgameSquadScanBoss]
    let initialPins: [String: Set<AgentID>]
    let onRunCustom: ([EndgameSquadScanBoss], [String: Set<AgentID>]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedBosses: [EndgameSquadScanBoss]
    @State private var pinsByEncounter: [String: Set<AgentID>]
    @State private var activeRoomIndex: Int = 0

    init(
        availableBosses: [EndgameSquadScanBoss],
        ownedAgents: [EndgameFace],
        initialBosses: [EndgameSquadScanBoss],
        initialPins: [String: Set<AgentID>],
        onRunCustom: @escaping ([EndgameSquadScanBoss], [String: Set<AgentID>]) -> Void
    ) {
        self.availableBosses = availableBosses
        self.ownedAgents = ownedAgents
        self.initialBosses = initialBosses
        self.initialPins = initialPins
        self.onRunCustom = onRunCustom
        _selectedBosses = State(initialValue: initialBosses)
        _pinsByEncounter = State(initialValue: initialPins)
    }

    private var availableAgentIDs: Set<AgentID> {
        Set(ownedAgents.map { AgentID($0.id) })
    }

    var body: some View {
        StationDrawer(.workspace, spacing: 18) {
            StationDrawerHeader("Custom scan", subtitle: "Swap bosses or pin agents per room.") {
                if !pinsByEncounter.isEmpty {
                    Button("Clear pins") {
                        pinsByEncounter = [:]
                    }
                    .publicText(EndgameStyle.scanMenuCompact)
                    .buttonStyle(.plain)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("BOSS LINEUP")
                    .publicText(EndgameStyle.kicker)
                    .padding(.horizontal, 4)

                VStack(spacing: 0) {
                    ForEach(Array(selectedBosses.enumerated()), id: \.element.id) { index, boss in
                        if index > 0 { StationHairline(leading: 16) }
                        bossRow(index: index, boss: boss)
                    }
                }
                .publicSurface(.drawerGroup())
            }

            if !ownedAgents.isEmpty, selectedBosses.indices.contains(activeRoomIndex) {
                let activeBoss = selectedBosses[activeRoomIndex]
                let roomPins = pinsByEncounter[activeBoss.id] ?? []
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("PIN AGENTS · \(activeBoss.rackLabel.uppercased())")
                            .publicText(EndgameStyle.kicker)
                        Spacer()
                        Text("\(roomPins.count) of 3 pinned")
                            .publicText(EndgameStyle.muted)
                    }
                    .padding(.horizontal, 4)

                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(Array(selectedBosses.enumerated()), id: \.element.id) { index, boss in
                                let count = pinsByEncounter[boss.id]?.count ?? 0
                                let selected = index == activeRoomIndex
                                Button {
                                    activeRoomIndex = index
                                } label: {
                                    HStack(spacing: 6) {
                                        if let attr = boss.primaryWeakness {
                                            EndgameAttributeGlyph(attribute: attr, size: 12)
                                        }
                                        Text(count > 0 ? "\(boss.rackLabel) (\(count))" : boss.rackLabel)
                                            .publicText(EndgameStyle.scanMenuCompact,
                                                        color: selected ? PublicColor.onLit : PublicColor.text)
                                    }
                                    .padding(.horizontal, 12)
                                    .frame(height: 34)
                                    .publicSurface(selected ? .litKey() : .drawerPill())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    .scrollClipDisabled()

                    let availableIDs = availableAgentIDs
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 10)], spacing: 10) {
                        ForEach(ownedAgents) { face in
                            let id = AgentID(face.id)
                            let isPinnedHere = roomPins.contains(id)
                            let isAllowed = EndgameSquadScanPlanner.canPin(
                                id,
                                to: activeBoss.id,
                                pinsByEncounter: pinsByEncounter,
                                availableIDs: availableIDs
                            )
                            Button {
                                pinsByEncounter = EndgameSquadScanPlanner.toggledPins(
                                    agentID: id,
                                    encounterID: activeBoss.id,
                                    in: pinsByEncounter,
                                    availableIDs: availableIDs
                                )
                            } label: {
                                VStack(spacing: 4) {
                                    ZStack(alignment: .topTrailing) {
                                        EndgameFaceChip(face: face, size: 54, radius: PublicRadius.instrument)
                                            .opacity(isAllowed ? 1 : 0.35)
                                        if isPinnedHere {
                                            EndgameSquadLockBadge()
                                                .padding(3)
                                        }
                                    }
                                    Text(face.name)
                                        .publicText(EndgameStyle.caption, color: isPinnedHere ? PublicColor.text : PublicColor.muted)
                                        .lineLimit(1)
                                }
                            }
                            .buttonStyle(.plain)
                            .disabled(!isAllowed)
                            .accessibilityLabel("\(face.name), \(isPinnedHere ? "pinned" : isAllowed ? "not pinned" : "used in another room")")
                        }
                    }
                    .padding(14)
                    .publicSurface(.drawerGroup())
                }
            }
        } footer: {
            LitKey("Scan Custom Lineup", fillsWidth: true) {
                onRunCustom(selectedBosses, pinsByEncounter)
                dismiss()
            }
            .padding(EdgeInsets(top: 12, leading: PublicMetric.gutter, bottom: 16, trailing: PublicMetric.gutter))
            .accessibilityIdentifier("endgame.squadScan.runCustomButton")
        }
        .sensoryFeedback(PublicHaptics.segment, trigger: activeRoomIndex)
        .sensoryFeedback(PublicHaptics.selection, trigger: CustomPicks(bosses: selectedBosses.map(\.name), pins: pinsByEncounter))
        .accessibilityIdentifier("endgame.squadScan.customSheet")
    }

    private func bossRow(index: Int, boss: EndgameSquadScanBoss) -> some View {
        let takenKeys = Set(selectedBosses.enumerated().compactMap { offset, item in
            offset == index ? nil : CodexKey.normalize(item.name)
        })
        let pinCount = pinsByEncounter[boss.id]?.count ?? 0
        return HStack(spacing: 12) {
            if let attr = boss.primaryWeakness {
                EndgameAttributeGlyph(attribute: attr, size: 16)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(boss.name)
                    .publicText(EndgameStyle.rowTitle)
                    .lineLimit(1)
                Text(pinCount > 0 ? "\(pinCount) pinned" : "Room \(index + 1)")
                    .publicText(EndgameStyle.muted)
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

            Menu {
                ForEach(availableBosses) { candidate in
                    let isTaken = takenKeys.contains(CodexKey.normalize(candidate.name))
                    let isCurrent = CodexKey.normalize(candidate.name) == CodexKey.normalize(boss.name)
                    Button {
                        replaceBoss(at: index, with: candidate)
                    } label: {
                        if isCurrent {
                            Label(candidate.name, systemImage: "checkmark")
                        } else {
                            Text(candidate.name)
                        }
                    }
                    .disabled(isTaken)
                }
            } label: {
                HStack(spacing: 4) {
                    Text("Swap")
                        .publicText(EndgameStyle.scanMenuCompact)
                    Image(systemName: "chevron.up.chevron.down")
                        .fixedPublicFont(.symbol(10, .semibold))
                        .foregroundStyle(PublicColor.detail)
                }
                .publicHitOutset(horizontal: 8, vertical: 10)
            }
            .buttonStyle(.plain)
        }
        .padding(EdgeInsets(top: 12, leading: 14, bottom: 12, trailing: 14))
    }

    /// A boss swap, a pin and Clear pins each tick once.
    private struct CustomPicks: Equatable {
        let bosses: [String]
        let pins: [String: Set<AgentID>]
    }

    private func replaceBoss(at index: Int, with candidate: EndgameSquadScanBoss) {
        guard selectedBosses.indices.contains(index) else { return }
        let encounterID = selectedBosses[index].id
        selectedBosses[index] = EndgameSquadScanBoss(
            id: encounterID,
            name: candidate.name,
            shortName: candidate.shortName,
            weaknesses: candidate.weaknesses,
            resistances: candidate.resistances,
            art: candidate.art,
            suggestedSpecialty: candidate.suggestedSpecialty,
            profile: candidate.profile
        )
    }
}

struct EndgameSquadLockBadge: View {
    var body: some View {
        ZStack {
            PublicSurface(
                shape: .capsule,
                paints: [.solid(PublicColor.text)],
                shadows: [
                    .outer(0, 1, 2, 0, 0x000000B3),
                    .outer(0, 0, 0, 1, 0x000000FF),
                ]
            )
            .equatable()
            Image(systemName: "lock.fill")
                .fixedPublicFont(.symbol(9.5, .bold))
                .foregroundStyle(PublicColor.ground)
        }
        .frame(width: 20, height: 20)
        .accessibilityHidden(true)
    }
}
