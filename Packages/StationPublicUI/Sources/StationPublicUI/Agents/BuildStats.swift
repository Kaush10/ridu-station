import StationCore
import StationDesignKit
import SwiftUI

struct BuildStats: View {
    let board: BuildBoard
    let available: CGFloat
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric private var minimumPairWidth: CGFloat = 300
    @State private var selected: StatKind?

    var body: some View {
        let stats = board.stats
        if stats.isEmpty {
            Text("No stats yet.")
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
            .sensoryFeedback(PublicHaptics.selection, trigger: selected)
            .accessibilityAction(.escape) { select(nil) }
        }
    }

    private func wells(_ stats: [BuildBoard.Stat], columns: Int) -> some View {
        let starts = Array(stride(from: 0, to: stats.count, by: columns))
        let room = available - 44 - 7 * CGFloat(starts.count - 1)
        let rowHeight = selected == nil ? min(68, max(44, (room / CGFloat(starts.count)).rounded(.down))) : 44
        return VStack(spacing: 7) {
            ForEach(starts, id: \.self) { start in
                let row = Array(stats[start...].prefix(columns))
                HStack(spacing: 8) {
                    ForEach(row) { stat in
                        if stat.detail != nil {
                            Button { select(selected == stat.id ? nil : stat.id) } label: { well(stat, height: rowHeight) }
                                .buttonStyle(AgentsPressStyle())
                                .accessibilityValue(selected == stat.id ? "Expanded" : "Collapsed")
                                .accessibilityHint(selected == stat.id ? "Hide stat details" : "Show stat details")
                        } else {
                            well(stat, height: rowHeight)
                        }
                    }
                    if row.count < columns { Color.clear.frame(maxWidth: .infinity) }
                }
                .fixedSize(horizontal: false, vertical: true)
                if let stat = row.first(where: { $0.id == selected }), let detail = stat.detail {
                    details(detail, stat: stat)
                        .id(stat.id)
                        .transition(reduceMotion ? AnyTransition.opacity : AnyTransition(.blurReplace).combined(with:
                            .scale(scale: 0.86, anchor: row.first?.id == stat.id ? .topLeading : .topTrailing)))
                }
            }
        }
    }

    private func well(_ stat: BuildBoard.Stat, height: CGFloat) -> some View {
        let important = stat.detail != nil
        let open = stat.id == selected
        let accent = open ? PublicColor.chromePolishedInk : PublicColor.amber
        return HStack(spacing: 3) {
            BuildStatSymbol(stat: stat.id, color: important ? accent : PublicColor.detail)
            Text(name(stat.id))
                .publicText(BuildStyle.labelStrong, color: important ? accent : PublicColor.figureDim)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Text(BuildFormat.amount(stat.amount))
                .publicText(PublicTextStyle(14, .bold, tabular: true), color: important ? accent : PublicColor.text)
                .publicRoll(number: stat.amount.value)
                .fixedSize()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: .infinity)
        .publicSurface(open ? AgentSheetStyle.satin(PublicRadius.instrument) : AgentSheetStyle.lcd(PublicRadius.instrument))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func name(_ kind: StatKind) -> String {
        kind == .anomalyProficiency ? "Anomaly Proficiency" : BuildFormat.statName(kind)
    }

    private func details(_ detail: BuildBoard.Stat.Detail, stat: BuildBoard.Stat) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            switch detail {
            case .kit(let targets):
                ForEach(targets, id: \.self) { target in
                    goal("Target", value: target.target, stat: stat, status: BuildOverviewWords.kitStatus(target),
                         met: target.isMet, reason: target.reason)
                }
            case .recommendation(let target, let remaining):
                let status = remaining > 0 ? "\(BuildFormat.value(remaining, stat: stat.id)) short" : "Met"
                goal("Recommended", value: target, stat: stat, status: status, met: remaining == 0)
            case .core:
                let bonuses = board.discMainAndSubstatBonuses(for: stat.id)
                HStack {
                    Text("Disc main + substats").publicText(BuildStyle.labelStrong, color: PublicColor.figureDim)
                    Spacer(minLength: 4)
                    Text(bonuses.isEmpty ? "No bonus" : bonuses.map { "+\(BuildFormat.amount($0))" }.joined(separator: " · "))
                        .publicText(BuildStyle.title)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .publicSurface(AgentSheetStyle.slotDetail)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private func goal(_ label: String, value: Double, stat: BuildBoard.Stat, status: String,
                      met: Bool, reason: String? = nil) -> some View {
        let color = met ? PublicColor.liveGreen : PublicColor.amber
        return VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(label).publicText(BuildStyle.body, color: PublicColor.figureDim)
                Text(BuildFormat.value(value, stat: stat.id)).publicText(AgentSheetStyle.tier(17))
                Spacer(minLength: 4)
                Text(status).publicText(BuildStyle.labelStrong, color: color)
            }
            ProgressView(value: min(1, max(0, stat.amount.value / value)))
                .tint(color)
                .accessibilityHidden(true)
            if let reason { Text(reason).publicText(BuildStyle.body, color: PublicColor.figureDim) }
        }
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
