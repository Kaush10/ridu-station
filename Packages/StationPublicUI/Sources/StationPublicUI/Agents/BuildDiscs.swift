import StationCore
import StationDesignKit
import SwiftUI

struct BuildDiscs: View {
    let board: BuildBoard
    let inspectSet: (BuildBoard.SetCount) -> Void
    @Binding var picked: DiscSlot?
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let weakest = board.weakest?.slot
        let shown = picked ?? weakest ?? board.slots.first?.slot
        let active = board.sets.filter { $0.pieces >= 2 }
        if !active.isEmpty {
            VStack(spacing: 6) {
                ForEach(active, id: \.id) { set in
                    Button {
                        inspectSet(set)
                    } label: {
                        setRow(set)
                    }
                    .buttonStyle(AgentsPressStyle())
                }
            }
            .padding(.horizontal, 2)
        }
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(DiscSlot.allCases, id: \.self) { slot in
                if let disc = board.slot(slot) {
                    Button {
                        withAnimation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion)) { picked = slot }
                    } label: {
                        BuildSlotCard(slot: disc, selected: slot == shown, weakest: weakest == slot)
                    }
                    .buttonStyle(AgentsPressStyle())
                    .accessibilityAddTraits(slot == shown ? .isSelected : [])
                } else {
                    emptySlot(slot)
                }
            }
        }
        .sensoryFeedback(PublicHaptics.selection, trigger: picked)
        if let shown, let disc = board.slot(shown) {
            BuildSlotDetail(slot: disc, headroom: shown == weakest ? board.weakest?.headroom : nil)
                .deckFace(shown)
        }
        switch board.state {
        case .graded: EmptyView()
        case .unbuilt(let discs): BuildProgressCard(board: board, discs: discs)
        case .ungraded: BuildUngradedCard(board: board)
        case .kit, .noProfile: BuildSuggestedCard(board: board)
        }
    }

    private func setRow(_ set: BuildBoard.SetCount) -> some View {
        HStack(spacing: 10) {
            if let disc = station.inputs.catalog.discSet(set.id) {
                DiscFace(set: disc, size: 36)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(set.name).publicText(BuildStyle.rowTitle)
                Text(set.pieces >= 4 ? "4-piece active" : "2-piece · \(set.bonus)")
                    .publicText(BuildStyle.small, color: set.pieces >= 4 ? PublicColor.up : PublicColor.detail)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .fixedPublicFont(.symbol(12, .semibold))
                .foregroundStyle(PublicColor.muted)
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func emptySlot(_ slot: DiscSlot) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("SLOT \(slot.rawValue)").publicText(PublicType.kicker)
            Text("Empty").publicText(BuildStyle.empty)
            if let aim = board.suggested?.mains[slot]?.first {
                Text(BuildFormat.statName(aim)).publicText(BuildStyle.slotName)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 77, alignment: .topLeading)
        .publicSurface(.instrumentWell(radius: 16))
    }
}

private struct BuildSlotCard: View {
    let slot: BuildBoard.Slot
    let selected: Bool
    let weakest: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 4) {
                Text("\(slot.slot.rawValue)").publicText(PublicTextStyle(12, .bold))
                    .frame(width: 21, height: 21)
                    .background(PublicColor.black.opacity(0.32), in: .circle)
                    .accessibilityLabel("Slot \(slot.slot.rawValue)")
                if weakest {
                    Circle().fill(PublicColor.amber).frame(width: 6, height: 6).accessibilityLabel("Weakest slot")
                }
                Spacer(minLength: 0)
                if let grade = slot.grade {
                    Text(grade.tier.rawValue).publicText(AgentSheetStyle.tier(14), color: selected ? PublicColor.amber : PublicColor.figureDim)
                } else {
                    Text("+\(slot.level)").publicText(BuildStyle.labelStrong)
                }
            }
            Text(BuildFormat.statName(slot.main.stat))
                .publicText(PublicTextStyle(13, .semibold))
                .lineLimit(1).minimumScaleFactor(0.75)
            if let grade = slot.grade {
                HStack(spacing: 5) {
                    ProgressView(value: min(1, grade.discEffectiveRolls / max(1, grade.theoreticalMaxWeightedRolls)))
                        .tint(PublicColor.liveGreen)
                        .accessibilityHidden(true)
                    Text(BuildFormat.rolls(grade.discEffectiveRolls))
                        .publicText(PublicTextStyle(11, .medium, tabular: true, color: PublicColor.figureDim))
                        .fixedSize()
                        .accessibilityLabel("\(BuildFormat.rolls(grade.discEffectiveRolls)) effective rolls")
                }
            } else {
                Text(BuildFormat.amount(slot.main)).publicText(BuildStyle.body)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 77, alignment: .topLeading)
        .background(selected ? PublicColor.amber.opacity(0.2) : PublicColor.black.opacity(0.24),
                    in: .rect(cornerRadius: PublicRadius.instrument))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

private struct BuildSlotDetail: View {
    let slot: BuildBoard.Slot
    let headroom: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("SLOT \(slot.slot.rawValue)\(slot.setName.map { " · \($0.uppercased())" } ?? "") · +\(slot.level)")
                    .publicText(PublicType.kicker)
                Spacer(minLength: 6)
                if let rank = slot.rarity {
                    Text(rank.rawValue).publicText(PublicTextStyle(11, .black, color: PublicColor.onLit))
                        .frame(width: 18, height: 18)
                        .background(rank == .s ? PublicColor.rankS : PublicColor.rankA, in: .rect(cornerRadius: 4))
                }
            }
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Main stat · \(BuildFormat.mainName(slot.main.stat))").publicText(BuildStyle.body)
                    Text(BuildFormat.amount(slot.main)).publicText(AgentSheetStyle.tier(30))
                }
                Spacer(minLength: 6)
                if let grade = slot.grade {
                    VStack(alignment: .trailing, spacing: 3) {
                        AgentSheetLCDFigure(text: "\(BuildFormat.rolls(grade.discEffectiveRolls)) / \(BuildFormat.rolls(grade.theoreticalMaxWeightedRolls))",
                                            amber: headroom != nil)
                        Text("EFF. ROLLS").publicText(PublicType.kicker)
                    }
                }
            }
            StationHairline()
            VStack(spacing: 4) {
                Text(slot.lines.isEmpty ? "NO SUBSTATS" : "SUBSTATS").publicText(PublicType.kicker).frame(maxWidth: .infinity, alignment: .leading)
                ForEach(slot.lines.sorted { ($0.useful ? 1 : 0, $0.rolls ?? 0) > ($1.useful ? 1 : 0, $1.rolls ?? 0) }, id: \.stat) { line in
                    HStack(spacing: 4) {
                        BuildStatSymbol(stat: line.stat)
                        Text(BuildFormat.statName(line.stat))
                            .publicText(PublicTextStyle(15, color: line.useful ? PublicColor.text : PublicColor.detail))
                        Spacer(minLength: 6)
                        ForEach(0..<(line.rolls ?? 0), id: \.self) { _ in
                            RoundedRectangle(cornerRadius: PublicRadius.tick).fill(line.useful ? PublicColor.lampGreen : PublicColor.inactiveMetal)
                                .frame(width: 6, height: 11)
                        }
                        Text(BuildFormat.line(line)).publicText(PublicTextStyle(15, .semibold, tabular: true))
                            .frame(minWidth: 70, alignment: .trailing)
                    }
                    .frame(minHeight: 22)
                    .accessibilityElement(children: .combine)
                }
            }
            if slot.grade != nil {
                StationHairline()
                HStack(spacing: 9) {
                    legend(PublicColor.lampGreen, "useful")
                    legend(PublicColor.inactiveMetal, "low value")
                    Spacer(minLength: 2)
                    if let headroom {
                        Text("Weakest · +\(BuildFormat.rolls(headroom)) headroom")
                            .publicText(BuildStyle.small, color: PublicColor.amber)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }
        }
        .padding(14)
        .publicSurface(AgentSheetStyle.slotDetail)
    }

    private func legend(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: PublicRadius.tick).fill(color).frame(width: 6, height: 10)
            Text(label).publicText(BuildStyle.small)
        }
    }
}
