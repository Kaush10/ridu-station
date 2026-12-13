import StationCore
import StationDesignKit
import SwiftUI

struct BuildDiscs: View {
    let board: BuildBoard
    let inspectSet: (BuildBoard.SetCount) -> Void
    @Binding var picked: DiscSlot?
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let weakest = board.weakest?.slot
        let shown = picked ?? weakest ?? board.slots.first?.slot
        let active = board.sets.filter { $0.pieces >= 2 }
        if !active.isEmpty {
            VStack(spacing: 2) {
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
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: typeSize.isAccessibilitySize ? 2 : 3), spacing: 8) {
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
                .animation(PublicMotion.reducedToFade(PublicMotion.deckMorph, reduceMotion), value: shown)
        }
        switch board.state {
        case .graded: EmptyView()
        case .unbuilt(let discs): BuildProgress(board: board, discs: discs)
        case .ungraded: BuildUngraded(board: board)
        case .kit, .noProfile: BuildSuggested(board: board)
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
        .frame(maxWidth: .infinity, minHeight: 82, alignment: .topLeading)
        .publicSurface(.instrumentWell(radius: 16))
    }
}

private struct BuildSlotCard: View {
    let slot: BuildBoard.Slot
    let selected: Bool
    let weakest: Bool

    var body: some View {
        let ink = selected ? PublicColor.chromePolishedInk : PublicColor.text
        let detail = selected ? PublicColor.chromeSatinInk : PublicColor.figureDim
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text("\(slot.slot.rawValue)").publicText(BuildStyle.small, color: detail)
                    .accessibilityLabel("Slot \(slot.slot.rawValue)")
                Text(BuildFormat.statName(slot.main.stat))
                    .publicText(PublicTextStyle(12, .medium), color: detail)
                    .lineLimit(1).minimumScaleFactor(0.78)
                Spacer(minLength: 0)
                if weakest {
                    Circle().fill(PublicColor.amber).frame(width: 7, height: 7).accessibilityLabel("Weakest slot")
                }
            }
            Text(BuildFormat.amount(slot.main)).publicText(AgentSheetStyle.tier(19), color: ink)
                .lineLimit(1).minimumScaleFactor(0.75)
            if let grade = slot.grade {
                HStack(spacing: 6) {
                    ProgressView(value: min(1, grade.discEffectiveRolls / max(1, grade.theoreticalMaxWeightedRolls)))
                        .tint(selected ? PublicColor.chromeSatinInk : PublicColor.liveGreen)
                        .accessibilityHidden(true)
                    Text(grade.tier.rawValue)
                        .publicText(AgentSheetStyle.tier(12), color: selected ? ink : PublicColor.amber)
                        .fixedSize()
                        .accessibilityLabel("\(grade.tier.rawValue), \(BuildFormat.rolls(grade.discEffectiveRolls)) effective rolls")
                }
            } else {
                Text("+\(slot.level)").publicText(BuildStyle.labelStrong, color: detail)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 82, alignment: .topLeading)
        .publicSurface(selected ? AgentSheetStyle.satin(16) : AgentSheetStyle.slot(16))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

private struct BuildSlotDetail: View {
    let slot: BuildBoard.Slot
    let headroom: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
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
                        .publicRoll(number: slot.main.value)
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
        .contentTransition(.opacity)
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background { PublicMorphSurface(AgentSheetStyle.slotDetail) }
    }

    private func legend(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: PublicRadius.tick).fill(color).frame(width: 6, height: 10)
            Text(label).publicText(BuildStyle.small)
        }
    }
}
