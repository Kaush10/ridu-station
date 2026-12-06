import StationCore
import StationDesignKit
import SwiftUI

struct PullsFarmingSheet: View {
    @Environment(PublicStation.self) private var station
    @State private var custom = false

    var body: some View {
        let context = PullsContext(station.inputs, engine: GachaProbabilityEngine())
        let budget = PullsForecast.Budget(context)
        let income = PullsBoard.Income(context, horizon: budget.horizon, projection: budget.projection,
                                      byHorizon: budget.byHorizon)
        StationDrawer(.heroPeek) {
            StationDisplayHeading("Farming Forecast Breakdown", size: 27)
            HStack(spacing: 6) {
                preset("Today", day: budget.today, context: context, budget: budget)
                preset("Phase 2", day: budget.phaseTwo, context: context, budget: budget)
                preset("Patch End", day: budget.patchEnd, context: context, budget: budget)
                Button("Custom") { custom.toggle() }.buttonStyle(.bordered)
            }
            if custom {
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
    }

    private func preset(_ label: String, day: GameDay?, context: PullsContext, budget: PullsForecast.Budget) -> some View {
        Button(label) {
            guard let day else { return }
            custom = false
            select(day, context: context)
        }
        .buttonStyle(.bordered)
        .disabled(day == nil)
        .accessibilityAddTraits(day == budget.horizon && !custom ? .isSelected : [])
    }

    private func select(_ day: GameDay, context: PullsContext) {
        Task { await station.setForecastHorizon(day, planID: context.planner.activePlanID) }
    }

    private func tier(_ plan: PatchIncomeCalculator.Plan, context: PullsContext,
                      budget: PullsForecast.Budget) -> some View {
        let selected = context.planner.income == plan
        return Button {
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
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
