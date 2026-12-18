import StationCore
import StationDesignKit
import SwiftUI

struct BuildDiscs: View {
    let board: BuildBoard
    let available: CGFloat
    let inspectSet: (BuildBoard.SetCount) -> Void
    @Binding var picked: DiscSlot?
    let inspectEngine: (BuildBoard.Engine) -> Void
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let weakest = board.weakest
        let shown = picked.flatMap(board.slot) ?? weakest.flatMap { board.slot($0.slot) } ?? board.slots.first
        let active = board.sets.filter { $0.pieces >= 2 }
        loadout(shown: shown?.slot)
            .sensoryFeedback(PublicHaptics.selection, trigger: picked) { _, next in next != nil }
        if !active.isEmpty {
            let inline = active.count == 2 && !typeSize.publicStacks
            let layout = inline ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 2))
            layout {
                ForEach(active, id: \.id) { set in
                    if inline, set.id != active.first?.id {
                        AgentSheetStyle.hairline.frame(width: 1, height: 30)
                    }
                    Button { inspectSet(set) } label: {
                        setRow(set, inline: inline)
                    }
                    .buttonStyle(AgentsPressStyle())
                }
            }
            .padding(.horizontal, 2)
        }
        if let shown {
            BuildSlotDetail(slot: shown, headroom: shown.slot == weakest?.slot ? weakest?.headroom : nil)
                .animation(PublicMotion.reducedToFade(PublicMotion.deckMorph, reduceMotion), value: shown.slot)
        } else {
            BuildSuggested(board: board)
        }
    }

    private func setRow(_ set: BuildBoard.SetCount, inline: Bool) -> some View {
        let bonus = set.pieces >= 4 ? "4pc active" : set.bonus == "2-piece on" ? "2pc active" : "2pc · \(set.bonus)"
        return HStack(spacing: inline ? 4 : 10) {
            if !inline, let disc = station.inputs.catalog.discSet(set.id) {
                DiscFace(set: disc, size: 36)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(set.name).publicText(inline ? PublicTextStyle(14, .semibold) : BuildStyle.rowTitle)
                Text(bonus)
                    .publicText(BuildStyle.small, color: set.pieces >= 4 ? PublicColor.up : PublicColor.detail)
            }
            .multilineTextAlignment(.leading)
            .minimumScaleFactor(0.86)
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .fixedPublicFont(.symbol(12, .semibold))
                .foregroundStyle(PublicColor.muted)
        }
        .frame(minHeight: 44)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func loadout(shown: DiscSlot?) -> some View {
        if typeSize.publicStacks {
            engine(size: 96).frame(maxWidth: .infinity)
            ForEach(DiscSlot.allCases, id: \.self) { slot in
                selector(slot, shown: shown, size: 56, left: false)
            }
        } else {
            let height = min(244, max(182, available - 310))
            GeometryReader { proxy in
                let wheel = DiscWheel(width: proxy.size.width, canvasHeight: height)
                ZStack {
                    DiscHousing(wheel: wheel)
                    engine(size: wheel.hub)
                    ForEach(DiscSlot.allCases, id: \.self) { slot in
                        let center = wheel.center(slot)
                        let left = center.x < wheel.width / 2
                        let span = min(center.x, wheel.width - center.x) + wheel.disc / 2
                        selector(slot, shown: shown, size: wheel.disc, left: left)
                            .frame(width: span, alignment: left ? .trailing : .leading)
                            .position(x: left ? span / 2 : wheel.width - span / 2, y: center.y)
                    }
                }
                .frame(width: wheel.width, height: height)
            }
            .frame(height: height)
        }
    }

    @ViewBuilder private func engine(size: CGFloat) -> some View {
        if let engine = board.engine {
            Button { inspectEngine(engine) } label: {
                let inputs = station.inputs
                WEngineDiscArt(engine: inputs.remoteArt ? inputs.catalog.wEngine(engine.id) : nil,
                               fallback: engine.art, name: engine.name, ringSize: size)
                    .id(engine.id)
                    .contentShape(.circle)
            }
            .buttonStyle(AgentsPressStyle())
            .accessibilityLabel("W-Engine, \(engine.name)")
            .accessibilityValue("Level \(engine.level), refinement \(engine.refinement)")
            .accessibilityIdentifier("build.discs.engine")
        } else {
            Image(systemName: "gearshape")
                .fixedPublicFont(.symbol(28, .medium))
                .foregroundStyle(PublicColor.inactiveMetal)
                .frame(width: size, height: size)
                .publicSurface(.instrumentWell(radius: size / 2))
                .accessibilityLabel("No W-Engine equipped")
        }
    }

    @ViewBuilder private func selector(_ slot: DiscSlot, shown: DiscSlot?, size: CGFloat, left: Bool) -> some View {
        let disc = board.slot(slot)
        let selected = slot == shown
        let weakest = board.report?.weakestSlot.slot == slot
        let label = HStack(spacing: size > 50 ? 13 : 10) {
            if left { readout(disc, slot: slot, left: true, weakest: weakest) }
            DiscSocket(slot: slot, disc: disc, selected: selected, size: size)
            if !left { readout(disc, slot: slot, left: false, weakest: weakest) }
        }
        .contentShape(.rect)
        if let disc {
            Button {
                guard !selected else { return }
                withAnimation(PublicMotion.reducedToFade(PublicMotion.tabSnap, reduceMotion)) { picked = slot }
            } label: { label }
            .buttonStyle(AgentsPressStyle())
            .accessibilityLabel("Slot \(slot.rawValue), \(disc.setName ?? "Drive Disc")")
            .accessibilityValue([BuildFormat.statName(disc.main.stat), BuildFormat.amount(disc.main),
                                 disc.grade.map { "\($0.tier.rawValue), \(BuildFormat.rolls($0.discEffectiveRolls)) effective rolls" },
                                 weakest ? "Weakest slot" : nil].compactMap { $0 }.joined(separator: ", "))
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("build.discs.slot.\(slot.rawValue)")
        } else {
            label.accessibilityElement(children: .combine)
        }
    }

    private func readout(_ disc: BuildBoard.Slot?, slot: DiscSlot, left: Bool, weakest: Bool) -> some View {
        VStack(alignment: left ? .trailing : .leading, spacing: 2) {
            if let disc {
                Text(BuildFormat.mainName(disc.main.stat))
                    .publicText(PublicTextStyle(12, .medium, color: PublicColor.figureDim, maxScale: 1.1))
                    .lineLimit(2)
                Text(disc.main.value.rounded() == disc.main.value ? BuildFormat.whole(disc.main) : BuildFormat.amount(disc.main))
                    .publicText(AgentSheetStyle.tier(15))
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                if let grade = disc.grade {
                    HStack(spacing: 4) {
                        if weakest { Circle().fill(PublicColor.figureDim).frame(width: 5, height: 5) }
                        GradeLetters(text: grade.tier.rawValue, size: 11)
                    }
                } else {
                    Text("+\(disc.level)").publicText(BuildStyle.small)
                }
            } else {
                Text("Empty").publicText(BuildStyle.body)
                if let aim = board.suggested?.mains[slot]?.first {
                    Text(BuildFormat.statName(aim)).publicText(BuildStyle.small).lineLimit(2)
                }
            }
        }
        .multilineTextAlignment(left ? .trailing : .leading)
        .minimumScaleFactor(0.76)
    }
}

nonisolated struct DiscWheel {
    let width: CGFloat
    static let height: CGFloat = 214
    var canvasHeight: CGFloat = DiscWheel.height
    var radius: CGFloat { min(canvasHeight * 0.38, width * 0.235) }
    var disc: CGFloat { max(44, radius * 0.70) }
    var hub: CGFloat { radius * 1.12 }

    func center(_ slot: DiscSlot) -> CGPoint {
        let angle = CGFloat(slot.rawValue + 1) * .pi / 3
        return CGPoint(x: width / 2 + radius * cos(angle), y: canvasHeight / 2 - radius * sin(angle))
    }
}

private struct DiscHousing: View {
    let wheel: DiscWheel

    var body: some View {
        ZStack {
            PublicSurface.metalKey()
                .frame(width: wheel.radius * 2.34, height: wheel.radius * 2.34)
            Circle()
                .strokeBorder(PublicColor.ground, lineWidth: 2)
                .frame(width: wheel.radius * 1.38, height: wheel.radius * 1.38)
            ForEach(DiscSlot.allCases, id: \.self) { slot in
                PublicSurface.metalKey()
                    .frame(width: wheel.disc + 10, height: wheel.disc + 10)
                    .position(wheel.center(slot))
                Capsule().fill(PublicColor.ground)
                    .frame(width: 10, height: 3)
                    .offset(y: -wheel.radius)
                    .rotationEffect(.degrees(Double(slot.rawValue) * 60))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct DiscSocket: View {
    let slot: DiscSlot
    let disc: BuildBoard.Slot?
    let selected: Bool
    let size: CGFloat
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            PublicSurface.instrumentWell(radius: size / 2)
            if let disc {
                let set = station.inputs.catalog.discSet(disc.setID)
                let url = set.flatMap { DiscFace.url(for: $0, detail: nil, size: size - 8) }
                PublicRemoteImage(station.inputs.remoteArt ? url : nil, fit: true) {
                    Image(systemName: "opticaldisc")
                        .fixedPublicFont(.symbol(26, .regular))
                        .foregroundStyle(PublicColor.inactiveMetal)
                }
                .frame(width: size - 8, height: size - 8)
                .clipShape(.circle)
            } else {
                Circle()
                    .strokeBorder(PublicColor.inactiveMetal, style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    .padding(5)
            }
            if let tier = disc?.grade?.tier, tier >= .god {
                GradeLight(tier: tier, surface: .disc(slot.rawValue)) {
                    Circle().inset(by: 3).strokeBorder(lineWidth: 1.5)
                }
            }
            Circle().strokeBorder(PublicColor.liveGreen, lineWidth: 2)
                .opacity(selected ? 1 : 0)
        }
        .frame(width: size, height: size)
        .overlay(alignment: .bottom) {
            Text("\(slot.rawValue)")
                .publicText(PublicTextStyle(11, .heavy, tabular: true, maxScale: 1.1),
                            color: selected ? PublicColor.onLit : PublicColor.text)
                .frame(width: 18, height: 18)
                .background(selected ? PublicColor.liveGreen : PublicColor.bezel, in: .circle)
                .overlay { Circle().strokeBorder(PublicColor.black.opacity(0.6)) }
                .offset(y: 4)
        }
        .scaleEffect(selected && !reduceMotion ? 1.06 : 1)
        .accessibilityLabel("Slot \(slot.rawValue)")
    }
}

private struct BuildSlotDetail: View {
    let slot: BuildBoard.Slot
    let headroom: Double?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var replacement: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(insertion: .opacity.animation(PublicMotion.light.delay(0.06)),
                           removal: .opacity.animation(PublicMotion.headDrumFade.speed(2)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("SLOT \(slot.slot.rawValue)\(slot.setName.map { " · \($0.uppercased())" } ?? "") · +\(slot.level)")
                    .publicText(PublicType.kicker)
                    .lineLimit(typeSize.publicStacks ? nil : 1)
                    .minimumScaleFactor(0.8)
                    .allowsTightening(true)
                Spacer(minLength: 6)
                if let tier = slot.grade?.tier {
                    GradeLetters(text: tier.rawValue, size: 20, lift: 1)
                        .fixedSize()
                        .frame(height: 18)
                        .id(tier)
                        .transition(replacement)
                        .accessibilityLabel("Disc grade \(tier.rawValue)")
                        .accessibilityIdentifier("build.discs.grade")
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
                        Text("\(BuildFormat.rolls(grade.discEffectiveRolls)) / \(BuildFormat.rolls(grade.theoreticalMaxWeightedRolls))")
                            .fixedPublicFont(.text(14, .bold, tabular: true))
                            .foregroundStyle(PublicColor.lcdInk)
                            .lineLimit(1)
                        Text("EFF. ROLLS").publicText(PublicType.kicker)
                    }
                }
            }
            StationHairline()
            VStack(spacing: 4) {
                if slot.lines.isEmpty { Text("NO SUBSTATS").publicText(PublicType.kicker) }
                let lines = slot.lines.sorted { ($0.useful ? 1 : 0, $0.rolls ?? 0) > ($1.useful ? 1 : 0, $1.rolls ?? 0) }
                // Keep each row in place when a shared stat has a different roll count on the next disc.
                ForEach(lines.enumerated(), id: \.offset) { _, line in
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
                    .id(line.stat)
                    .transition(replacement)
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
                            .publicText(BuildStyle.small, color: PublicColor.figureDim)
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
