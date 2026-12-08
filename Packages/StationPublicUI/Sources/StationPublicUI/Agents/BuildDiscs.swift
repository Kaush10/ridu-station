import StationCore
import StationDesignKit
import SwiftUI

struct BuildDiscs: View {
    let board: BuildBoard
    @Binding var picked: DiscSlot?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let weakest = board.weakest?.slot
        let shown = picked ?? weakest ?? board.slots.first?.slot
        VStack(spacing: 8) {
            if !board.sets.isEmpty {
                HStack(spacing: 8) {
                    ForEach(board.sets.prefix(2), id: \.id) { set in BuildSetCard(set: set) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(DiscSlot.allCases, id: \.self) { slot in
                    if let face = board.slot(slot) {
                        Button {
                            withAnimation(PublicMotion.unlessReduced(PublicMotion.land, reduceMotion)) { picked = slot }
                        } label: {
                            BuildSlotCard(slot: face, lifted: slot == shown && board.report != nil,
                                          graded: board.report != nil)
                        }
                        .buttonStyle(AgentsPressStyle())
                        .disabled(board.report == nil)
                    } else {
                        BuildEmptySlot(slot: slot, aim: board.suggested?.mains[slot]?.first)
                    }
                }
            }
        }
        .padding(12)
        .publicSurface(BuildStyle.card)
        .sensoryFeedback(PublicHaptics.selection, trigger: picked)
        switch board.state {
        case .graded:
            if let shown, let face = board.slot(shown) {
                BuildSlotDetail(slot: face, isWeakest: shown == weakest, headroom: board.weakest?.headroom)
            }
        case .unbuilt(let discs): BuildProgressCard(board: board, discs: discs)
        case .ungraded: BuildUngradedCard(board: board)
        case .kit, .noProfile: BuildSuggestedCard(board: board)
        }
    }
}

struct BuildSetCard: View {
    let set: BuildBoard.SetCount

    var body: some View {
        HStack(spacing: 10) {
            AgentsDiscGlyph(set: set.name, size: 34)
            VStack(alignment: .leading, spacing: 4) {
                Text(set.name).publicText(BuildStyle.rowTitle).lineLimit(2).minimumScaleFactor(0.85)
                BuildCells(lit: set.pieces, of: set.pieces >= 4 ? 4 : 2, height: 6).frame(width: set.pieces >= 4 ? 40 : 20)
                Text(set.bonus).publicText(BuildStyle.body).lineLimit(1).minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .publicSurface(.well(radius: 14))
        .accessibilityElement(children: .combine)
    }
}

struct BuildSlotCard: View {
    let slot: BuildBoard.Slot
    let lifted: Bool
    let graded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                BuildDiscMark(set: slot.setName, slot: slot.slot, size: 34, rarity: nil)
                VStack(alignment: .leading, spacing: 0) {
                    Text(BuildFormat.mainName(slot.main.stat)).publicText(BuildStyle.slotName).lineLimit(1)
                    Text(BuildFormat.amount(slot.main)).publicText(BuildStyle.slotValue).lineLimit(1).minimumScaleFactor(0.7)
                }
                Spacer(minLength: 0)
            }
            if graded, let grade = slot.grade {
                HStack(spacing: 6) {
                    Text(grade.tier.rawValue).publicText(BuildStyle.discTier, color: AgentsStyle.tierInk(grade.tier))
                        .fixedSize().frame(minWidth: 34)
                    HStack(spacing: 2) {
                        ForEach(Array(cells.enumerated()), id: \.offset) { _, useful in
                            Rectangle().fill(useful ? PublicColor.lampGreen : PublicColor.inactiveMetal).frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: 6)
                    Text(BuildFormat.discRolls(grade)).publicText(BuildStyle.slotName)
                        .fixedSize()
                }
            } else {
                Text(slot.lines.map { BuildFormat.statName($0.stat) }.joined(separator: " · "))
                    .publicText(PublicTextStyle(12, color: PublicColor.detail, maxScale: 1.3))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
        .publicSurface(lifted ? BuildStyle.lifted : PublicSurface.well(radius: 14))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(lifted ? .isSelected : [])
    }

    private var cells: [Bool] {
        slot.lines.sorted { $0.useful && !$1.useful }.flatMap { Array(repeating: $0.useful, count: $0.rolls ?? 0) }
    }
}

struct BuildEmptySlot: View {
    let slot: DiscSlot
    let aim: StatKind?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(slot.rawValue)").publicText(PublicTextStyle(13, .bold, expanded: true, color: PublicColor.faint, maxScale: 1))
                .frame(width: 34, height: 34)
                .overlay { Circle().strokeBorder(PublicColor.unlit, lineWidth: 1.5) }
            VStack(alignment: .leading, spacing: 2) {
                Text("Empty").publicText(BuildStyle.empty)
                if let aim { Text(BuildFormat.mainName(aim)).publicText(BuildStyle.slotName) }
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
        .background { PublicSurface.instrumentWell(radius: 14).equatable() }
    }
}

struct BuildSlotDetail: View {
    let slot: BuildBoard.Slot
    let isWeakest: Bool
    let headroom: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Slot \(slot.slot.rawValue)\(slot.setName.map { " · \($0)" } ?? "") · +\(slot.level)").publicText(BuildStyle.label)
                    Spacer(minLength: 8)
                    if let grade = slot.grade {
                        Text(grade.tier.rawValue).publicText(BuildStyle.discTier, color: AgentsStyle.tierInk(grade.tier))
                    }
                }
                HStack(alignment: .firstTextBaseline) {
                    Text("\(BuildFormat.mainName(slot.main.stat)) \(BuildFormat.amount(slot.main))")
                        .publicText(PublicTextStyle(22, .bold, maxScale: 1.2))
                    Spacer(minLength: 8)
                    if let grade = slot.grade {
                        PublicFigure(BuildFormat.rolls(min(grade.discEffectiveRolls, grade.theoreticalMaxWeightedRolls)),
                                     unit: " of \(BuildFormat.rolls(grade.theoreticalMaxWeightedRolls)) eff. rolls",
                                     style: PublicTextStyle(13, .bold, maxScale: 1.3), unitStyle: BuildStyle.label)
                    }
                }
            }
            VStack(spacing: 0) {
                ForEach(slot.lines.sorted { ($0.useful ? 1 : 0, $0.rolls ?? 0) > ($1.useful ? 1 : 0, $1.rolls ?? 0) }, id: \.stat) { line in
                    HStack(spacing: 12) {
                        Text(BuildFormat.statName(line.stat)).publicText(PublicTextStyle(15, color: line.useful ? PublicColor.text : PublicColor.detail))
                        Spacer(minLength: 8)
                        HStack(spacing: 3) {
                            ForEach(0..<(line.rolls ?? 0), id: \.self) { _ in
                                Rectangle().fill(line.useful ? PublicColor.lampGreen : PublicColor.inactiveMetal).frame(width: 8, height: 6)
                            }
                        }
                        Text(BuildFormat.line(line)).publicText(BuildStyle.lineValue).frame(minWidth: 64, alignment: .trailing)
                    }
                    .padding(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
                    .overlay(alignment: .bottom) { BuildStyle.hairline.frame(height: 1).padding(.leading, 12) }
                    .accessibilityElement(children: .combine)
                }
            }
            .publicSurface(.well(radius: 14))
            HStack(spacing: 12) {
                legend(PublicColor.lampGreen, "useful roll")
                legend(PublicColor.inactiveMetal, "low value")
                Spacer(minLength: 4)
                if isWeakest, let headroom {
                    Text("Weakest slot · \(Text("+\(BuildFormat.rolls(headroom)) headroom").foregroundStyle(PublicColor.up))")
                        .publicText(BuildStyle.small)
                }
            }
        }
        .padding(16)
        .publicSurface(BuildStyle.card)
    }

    private func legend(_ color: Color, _ title: String) -> some View {
        HStack(spacing: 5) {
            Rectangle().fill(color).frame(width: 8, height: 6)
            Text(title).publicText(BuildStyle.small)
        }
    }
}
