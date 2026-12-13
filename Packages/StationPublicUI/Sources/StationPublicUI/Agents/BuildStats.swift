import StationCore
import StationDesignKit
import SwiftUI

struct BuildStats: View {
    let board: BuildBoard
    var isReading = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var direction
    @ScaledMetric private var minimumPairWidth: CGFloat = 300
    @ScaledMetric private var focusHeight: CGFloat = 190
    @Namespace private var morph
    @State private var selected: StatKind?

    var body: some View {
        let stats = board.stats
        let important = stats.filter { $0.detail != nil }
        let index = important.firstIndex { $0.id == selected }
        if stats.isEmpty {
            Text(isReading ? "Reading \(board.agent.name)’s build…" : "No stats available for \(board.agent.name) yet.")
                .publicText(BuildStyle.body)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Stats").publicText(BuildStyle.sectionTitle).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text("Outside combat").publicText(BuildStyle.label)
                }
                ViewThatFits(in: .horizontal) {
                    if !typeSize.publicStacks {
                        wells(stats, columns: 2).frame(idealWidth: minimumPairWidth)
                    }
                    wells(stats, columns: 1)
                }
                if let report = board.report, report.kitFloorApplied,
                   let floor = BuildOverviewWords.kitFloor(from: BuildGrade.Tier(score: report.discScore), to: report.undockedTier) {
                    Text(floor).publicText(BuildStyle.body)
                }
            }
            .frame(minHeight: important.isEmpty ? 0 : focusHeight, alignment: .top)
            .accessibilityHidden(index != nil)
            .overlay {
                if let index {
                    Button { select(nil) } label: {
                        RoundedRectangle(cornerRadius: PublicRadius.tile)
                            .fill(.ultraThinMaterial)
                            .overlay {
                                RoundedRectangle(cornerRadius: PublicRadius.tile).fill(PublicColor.black.opacity(0.35))
                            }
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel("Close stat details")
                    .padding(-12)
                    GeometryReader { proxy in
                        let bounds = proxy.frame(in: .local)
                        let viewport = proxy.bounds(of: .scrollView) ?? bounds
                        let top = min(bounds.height - focusHeight, max(0, viewport.minY))
                        let bottom = max(top + focusHeight, min(bounds.height, viewport.maxY))
                        inspector(important, index: index)
                            .frame(width: bounds.width, height: bottom - top)
                            .offset(y: top)
                    }
                }
            }
            .sensoryFeedback(PublicHaptics.detent, trigger: selected) { _, next in next != nil }
            .onChange(of: board.agent.id) { selected = nil }
        }
    }

    private func wells(_ stats: [BuildBoard.Stat], columns: Int) -> some View {
        Grid(horizontalSpacing: 8, verticalSpacing: 7) {
            ForEach(Array(stride(from: 0, to: stats.count, by: columns)), id: \.self) { start in
                GridRow {
                    ForEach(stats[start...].prefix(columns)) { stat in
                        if stat.detail != nil {
                            Button { select(stat.id) } label: { well(stat) }
                                .buttonStyle(.plain)
                                .accessibilityHint("Shows stat details")
                        } else {
                            well(stat)
                        }
                    }
                }
            }
        }
    }

    private func well(_ stat: BuildBoard.Stat) -> some View {
        let important = stat.detail != nil
        return HStack(spacing: 3) {
            BuildStatSymbol(stat: stat.id, color: important ? PublicColor.amber : PublicColor.detail)
            Text(name(stat.id))
                .publicText(BuildStyle.labelStrong, color: important ? PublicColor.amber : PublicColor.figureDim)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Text(BuildFormat.amount(stat.amount))
                .publicText(PublicTextStyle(14, .bold, tabular: true), color: important ? PublicColor.amber : PublicColor.text)
                .fixedSize()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 44, maxHeight: .infinity)
        .background {
            if selected != stat.id {
                Color.clear
                    .publicSurface(AgentSheetStyle.lcd(PublicRadius.instrument))
                    .modifier(BuildGeometry(id: stat.id.rawValue, namespace: morph, reduceMotion: reduceMotion))
            }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func name(_ kind: StatKind) -> String {
        kind == .anomalyProficiency ? "Anomaly Proficiency" : BuildFormat.statName(kind)
    }

    private func inspector(_ stats: [BuildBoard.Stat], index: Int) -> some View {
        let stat = stats[index]
        return VStack(spacing: 10) {
            Text("\(name(stat.id)) · \(BuildFormat.amount(stat.amount))")
                .publicText(BuildStyle.title)
            detents(stats, index: index)
            // Keep the track under the finger when another stat has more goals.
            ZStack(alignment: .top) {
                ForEach(stats) { item in
                    details(item)
                        .opacity(item.id == stat.id ? 1 : 0)
                        .accessibilityHidden(item.id != stat.id)
                }
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityAdjustableAction { adjustment in
            let next = index + (adjustment == .increment ? 1 : -1)
            if stats.indices.contains(next) { select(stats[next].id) }
        }
        .accessibilityAction(.escape) { select(nil) }
        .accessibilitySortPriority(1)
    }

    @ViewBuilder private func details(_ stat: BuildBoard.Stat) -> some View {
        switch stat.detail {
        case .kit(let targets):
            VStack(spacing: 8) {
                ForEach(targets, id: \.self) { target in
                    goal("Target", value: target.target, stat: stat.id, status: BuildOverviewWords.kitStatus(target),
                         met: target.isMet, reason: target.reason)
                }
            }
        case .recommendation(let target, let remaining):
            let status = remaining > 0 ? "\(BuildFormat.value(remaining, stat: stat.id)) short" : "Met"
            goal("Recommended", value: target, stat: stat.id, status: status, met: remaining == 0)
        case .core:
            Text("Core stat for \(board.agent.name)").publicText(BuildStyle.body)
        case nil:
            EmptyView()
        }
    }

    private func goal(_ label: String, value: Double, stat: StatKind, status: String, met: Bool, reason: String? = nil) -> some View {
        VStack(spacing: 3) {
            Text("\(label) \(BuildFormat.value(value, stat: stat)) · \(status)")
                .publicText(PublicType.tileName, color: met ? PublicColor.up : PublicColor.amber)
            if let reason { Text(reason).publicText(BuildStyle.body) }
        }
    }

    private func detents(_ stats: [BuildBoard.Stat], index: Int) -> some View {
        HStack(spacing: 0) {
            ForEach(stats) { stat in
                if stat.id != stats.first?.id { Spacer(minLength: 0) }
                Circle()
                    .fill(PublicColor.black.opacity(0.26))
                    .frame(width: 7, height: 7)
                    .frame(width: 44, height: 44)
                    .overlay {
                        if stat.id == selected {
                            PublicSurface.litKey(shape: .capsule)
                                .frame(width: 36, height: 36)
                                .modifier(BuildGeometry(id: "thumb", namespace: morph, reduceMotion: reduceMotion))
                        }
                    }
            }
        }
        .frame(maxWidth: .infinity)
        .animation(PublicMotion.unlessReduced(PublicMotion.tabSnap, reduceMotion), value: index)
        .background(PublicColor.white.opacity(0.9), in: .capsule)
        .padding(6)
        .publicSurface(.metalKey())
        .modifier(BuildGeometry(id: stats[index].id.rawValue, namespace: morph, reduceMotion: reduceMotion))
        .overlay {
            GeometryReader { proxy in
                Color.clear.contentShape(.capsule)
                    .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                        let fraction = (drag.location.x - 28) / max(1, proxy.size.width - 56)
                        let position = direction == .rightToLeft ? 1 - fraction : fraction
                        let next = min(stats.count - 1, max(0, Int((position * CGFloat(stats.count - 1)).rounded())))
                        if stats[next].id != selected { selected = stats[next].id }
                    })
            }
        }
        .accessibilityHidden(true)
    }

    private func select(_ stat: StatKind?) {
        withAnimation(reduceMotion ? PublicMotion.wellReduced : PublicMotion.deckMorph) { selected = stat }
    }
}

struct BuildStatSymbol: View {
    let stat: StatKind
    var color = PublicColor.detail

    var body: some View {
        Image(systemName: symbol)
            .fixedPublicFont(.symbol(13, .semibold))
            .foregroundStyle(color)
            .frame(width: 17, height: 17)
            .accessibilityHidden(true)
    }

    private var symbol: String {
        switch stat {
        case .hp, .flatHP, .hpPercent: "heart.fill"
        case .atk, .flatATK, .atkPercent: "bolt.fill"
        case .def, .flatDEF, .defPercent: "shield.fill"
        case .impact, .impactPercent: "burst.fill"
        case .critRate: "scope"
        case .critDMG: "sparkles"
        case .pen, .penRatio: "arrow.up.forward.circle.fill"
        case .anomalyProficiency: "waveform"
        case .anomalyMastery, .anomalyMasteryPercent: "atom"
        case .energyRegen, .energyRegenPercent: "battery.100percent.bolt"
        case .sheerForce: "diamond.fill"
        case .physicalDMG: "circle.hexagongrid.fill"
        case .fireDMG: "flame.fill"
        case .iceDMG: "snowflake"
        case .electricDMG: "bolt.circle.fill"
        case .etherDMG: "hexagon.fill"
        case .windDMG: "wind"
        }
    }
}
