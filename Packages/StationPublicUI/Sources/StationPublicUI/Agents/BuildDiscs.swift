import StationCore
import StationDesignKit
import SwiftUI

struct BuildDiscs: View {
    let board: BuildBoard
    let root: PublicRoot
    @Binding var picked: DiscSlot?
    @Environment(PublicStation.self) private var station
    @Environment(PublicNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let weakest = board.weakest?.slot
        let shown = picked ?? weakest ?? board.slots.first?.slot
        if !board.sets.isEmpty {
            VStack(spacing: 10) {
                ForEach(board.sets.filter { $0.pieces >= 2 }, id: \.id) { set in
                    Button {
                        navigation.present(.driveDisc(id: set.id, name: set.name), on: root)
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
                        BuildSlotCard(slot: disc, selected: slot == shown && (board.report != nil || picked != nil), weakest: weakest == slot)
                    }
                    .buttonStyle(AgentsPressStyle())
                    .disabled(board.report == nil)
                    .accessibilityAddTraits(slot == shown && board.report != nil ? .isSelected : [])
                } else {
                    emptySlot(slot)
                }
            }
        }
        .sensoryFeedback(PublicHaptics.selection, trigger: picked)
        switch board.state {
        case .graded:
            if let shown, let disc = board.slot(shown) {
                BuildSlotDetail(slot: disc, headroom: shown == weakest ? board.weakest?.headroom : nil)
                    .deckFace(shown)
            }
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
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(set.name).publicText(PublicTextStyle(14, .semibold))
                Spacer(minLength: 0)
                Text(set.pieces >= 4 ? "4-piece on" : "2-pc · \(set.bonus)")
                    .publicText(PublicTextStyle(12, color: set.pieces >= 4 ? PublicColor.up : PublicColor.detail))
                    .multilineTextAlignment(.trailing)
            }
            Image(systemName: "chevron.right")
                .fixedPublicFont(.symbol(12, .semibold))
                .foregroundStyle(PublicColor.muted)
        }
        .frame(minHeight: 36)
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

    private var text: Color { selected ? PublicColor.onLit : PublicColor.text }
    private var detail: Color { selected ? PublicColor.onLit.opacity(0.75) : PublicColor.muted }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text("\(slot.slot.rawValue) \(BuildFormat.statName(slot.main.stat))")
                    .publicText(PublicTextStyle(12, .medium, color: detail))
                Spacer(minLength: 0)
                if weakest {
                    Circle().fill(PublicColor.amber).frame(width: 7, height: 7).accessibilityLabel("Weakest slot")
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(BuildFormat.amount(slot.main))
                    .publicText(PublicTextStyle(17, .bold, expanded: true, tabular: true), color: text)
                    .minimumScaleFactor(0.55)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let grade = slot.grade {
                    Text(grade.tier.rawValue)
                        .publicText(AgentSheetStyle.tier(selected ? 11 : 15), color: tierInk(grade.tier))
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            if let grade = slot.grade {
                HStack(spacing: 6) {
                    GeometryReader { box in
                        let progress = grade.discEffectiveRolls / max(1, grade.theoreticalMaxWeightedRolls)
                        Capsule().fill(PublicColor.lampOff)
                            .overlay(alignment: .leading) {
                                Capsule().fill(selected ? PublicColor.onLit : PublicColor.lampGreen)
                                    .frame(width: box.size.width * min(1, max(0, progress)))
                            }
                    }
                    .frame(height: 4)
                    Text(BuildFormat.rolls(grade.discEffectiveRolls)).publicText(PublicTextStyle(10, .medium, color: detail))
                }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .padding(EdgeInsets(top: 10, leading: 10, bottom: 11, trailing: 10))
        .frame(maxWidth: .infinity, minHeight: 77, alignment: .topLeading)
        .publicSurface(selected ? AgentSheetStyle.satin(16) : AgentSheetStyle.slot(16))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func tierInk(_ tier: BuildGrade.Tier) -> Color {
        switch tier {
        case .b: selected ? Color(rgba: 0xB45309FF) : Color(rgba: 0xF59E0BFF)
        case .a: Color(rgba: 0xC86BFFFF)
        case .s, .ss, .sss, .god: PublicColor.amber
        case .zero: detail
        }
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
                    Text(BuildFormat.mainName(slot.main.stat)).publicText(BuildStyle.small)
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
                ForEach(slot.lines.sorted { ($0.useful ? 1 : 0, $0.rolls ?? 0) > ($1.useful ? 1 : 0, $1.rolls ?? 0) }, id: \.stat) { line in
                    HStack(spacing: 4) {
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
