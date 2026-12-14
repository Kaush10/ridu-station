import StationCore
import StationDesignKit
import SwiftUI

struct PullsFarmingSheet: View {
    private enum Preset: String, CaseIterable {
        case today = "Today"
        case phaseTwo = "Phase 2"
        case patchEnd = "Patch End"
        case custom = "Custom"

        func day(in budget: PullsForecast.Budget) -> GameDay? {
            switch self {
            case .today: budget.today
            case .phaseTwo: budget.phaseTwo
            case .patchEnd: budget.patchEnd
            case .custom: nil
            }
        }
    }

    @Environment(PublicStation.self) private var station
    @State private var chosenPreset: Preset?
    @State private var picks = 0

    var body: some View {
        let context = PullsContext(station.inputs, engine: GachaProbabilityEngine())
        let budget = PullsForecast.Budget(context)
        let income = PullsBoard.Income(context, horizon: budget.horizon, projection: budget.projection,
                                      byHorizon: budget.byHorizon)
        let selected = selectedPreset(in: budget)
        StationDrawer(.heroPeek) {
            StationDrawerHeader("Farming Forecast Breakdown")
            HStack(spacing: 6) {
                ForEach(Preset.allCases, id: \.self) { preset in
                    let day = preset.day(in: budget)
                    Button(preset.rawValue) {
                        guard preset != selected else { return }
                        picks += 1
                        chosenPreset = preset
                        if let day { select(day, context: context) }
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .tint(preset == selected ? PublicColor.white : PublicColor.machined)
                    .foregroundStyle(preset == selected ? PublicColor.black : PublicColor.white)
                    .disabled(day == nil && preset != .custom)
                    .accessibilityAddTraits(preset == selected ? .isSelected : [])
                }
            }
            if selected == .custom {
                DatePicker(
                    "Horizon",
                    selection: Binding(get: { context.clock.start(of: budget.horizon).addingTimeInterval(43_200) },
                                       set: { select(context.clock.day(containing: $0), context: context) }),
                    in: context.clock.start(of: budget.today)...,
                    displayedComponents: .date
                )
                .environment(\.timeZone, context.input.region.timeZone)
            }
            HStack(spacing: 8) {
                ForEach(PatchIncomeCalculator.Plan.allCases, id: \.self) { plan in
                    tier(plan, context: context, budget: budget)
                }
            }
            HStack {
                Text(income.title).publicText(PullsStyle.kicker)
                Spacer()
                Text("\(PullsFormat.signed(income.added)) pulls").publicText(PullsStyle.body)
            }
            if income.lines.isEmpty {
                Text(budget.horizon == budget.today ? "Wallet only today." : income.total).publicText(PullsStyle.detail)
            } else {
                Text(income.total).publicText(PullsStyle.detail)
                ForEach(income.lines, id: \.self) { line in
                    PullsHairline()
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(line.title).publicText(PullsStyle.cardTitle)
                            Text(line.rule).publicText(PullsStyle.muted)
                        }
                        Spacer(minLength: 8)
                        Text(line.amount).publicText(PullsStyle.detail)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .sensoryFeedback(PublicHaptics.selection, trigger: picks)
    }

    private func selectedPreset(in budget: PullsForecast.Budget) -> Preset {
        if let chosenPreset, chosenPreset == .custom || chosenPreset.day(in: budget) == budget.horizon {
            return chosenPreset
        }
        return Preset.allCases.first { $0.day(in: budget) == budget.horizon } ?? .custom
    }

    private func select(_ day: GameDay, context: PullsContext) {
        Task { await station.setForecastHorizon(day, planID: context.planner.activePlanID) }
    }

    private func tier(_ plan: PatchIncomeCalculator.Plan, context: PullsContext,
                      budget: PullsForecast.Budget) -> some View {
        let selected = context.planner.income == plan
        return Button {
            guard !selected else { return }
            picks += 1
            Task { await station.setIncome(plan) }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(plan == .passAndCityFund ? "+Pass & Fund" : plan.pullsKey)
                    .publicText(PullsStyle.caption)
                Text(PullsFormat.signed((budget.byPlan[plan] ?? context.walletNow) - context.walletNow))
                    .publicText(PullsStyle.cardTitle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(9)
            .publicSurface(selected ? .drawerGroup(radius: PublicRadius.well) : .well(radius: PublicRadius.well))
        }
        .buttonStyle(EventsPressStyle(feel: nil))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
