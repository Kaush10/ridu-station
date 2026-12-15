import StationCore
import StationDesignKit
import SwiftUI

struct PullsFarmingSheet: View {
    var preview: (PullsBoard.Simulation?) -> Void = { _ in }

    var body: some View {
        PullsWalletSheet(forecastOnly: true, preview: preview)
    }
}

struct PullsForecastFields: View {
    @Binding var draft: PullsWalletDraft
    let model: PullsBudgetPreview
    @Environment(\.dynamicTypeSize) private var typeSize

    private var budget: PullsForecast.Budget { model.budget }
    private var context: PullsContext { model.context }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(spacing: 10) {
                NavigationLink(value: PullsBudgetPage.date) {
                    PullsBudgetRow(title: "Save until",
                                   value: "\(context.format.day(budget.horizon)), \(budget.horizon.year)")
                }
                .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
                Picker("Income plan", selection: $draft.income) {
                    Text("Free").tag(PatchIncomeCalculator.Plan.f2p)
                    Text("Pass").tag(PatchIncomeCalculator.Plan.interKnotPass)
                    Text("Pass + Fund").tag(PatchIncomeCalculator.Plan.passAndCityFund)
                }
                .pickerStyle(.segmented)
                .controlSize(.large)
                .sensoryFeedback(PublicHaptics.segment, trigger: draft.income)
            }

            if let projection = budget.projection {
                readout(projection)
                VStack(spacing: 0) {
                    ForEach(PullsIncomeGroup.allCases, id: \.self) { group in
                        let lines = projection.lines.filter { PullsIncomeGroup($0.source) == group }
                        if !lines.isEmpty {
                            if group != .routine { PullsHairline() }
                            HStack(alignment: .firstTextBaseline) {
                                Text(group.rawValue).publicText(PublicTextStyle(15, .medium))
                                Spacer(minLength: 8)
                                Text(PullsFormat.number(lines.reduce(0) { $0 + $1.polychromes }))
                                    .publicText(PullsStyle.cardTitle)
                            }
                            .frame(minHeight: PublicMetric.tap)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                Text(footnote).publicText(.budgetNote)
                NavigationLink(value: PullsBudgetPage.breakdown) {
                    PullsBudgetRow(title: "Reward details", value: "")
                }
                .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
            } else {
                Text(budget.horizon == budget.today ? "Today uses your wallet balance only."
                     : "A banner calendar is needed to estimate income.").publicText(.budgetNote)
            }
        }
    }

    private func readout(_ projection: PatchIncomeCalculator.Projection) -> some View {
        let added = budget.byHorizon - context.walletNow
        let wallet = context.planner.wallet ?? .empty
        let projected = wallet.adding(polychromes: projection.polychromes,
                                      encryptedMasterTapes: projection.encryptedMasterTapes) ?? wallet
        let remainder = projected.polychromes % PullWallet.polychromesPerPull
        let layout = typeSize.publicStacks ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            VStack(alignment: .leading, spacing: 4) {
                Text("ESTIMATED INCOME").publicText(PublicType.kicker, color: PublicColor.detail)
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(PullsFormat.signed(added))
                        .publicText(PullsStyle.incomeFigure)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .publicRoll(number: Double(added))
                    Text("pulls").publicText(PullsStyle.pullsUnit)
                }
            }
            if !typeSize.publicStacks { Spacer(minLength: 0) }
            VStack(alignment: typeSize.publicStacks ? .leading : .trailing, spacing: 5) {
                Text("\(PullsFormat.number(projection.polychromes)) Polychromes")
                    .publicText(PullsStyle.rowTitle)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if projection.encryptedMasterTapes > 0 {
                    Text("+\(projection.encryptedMasterTapes) encrypted tapes").publicText(.budgetNote)
                }
                Text("\(remainder) left over").publicText(.budgetNote)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
        .padding(14)
        .publicSurface(.instrumentWell(radius: 16))
        .accessibilityElement(children: .combine)
    }

    private var footnote: String {
        let date = context.format.day(budget.today)
        let claims = context.input.claimed.isEmpty ? "" : " Already claimed rewards are excluded."
        return "From \(date).\(claims) Your wallet still holds \(PullsFormat.number(context.walletNow)) pulls."
    }
}

private enum PullsIncomeGroup: String, CaseIterable {
    case routine = "Daily and weekly rewards"
    case endgame = "Shiyu and Deadly Assault"
    case events = "Events and livestream"
    case paid = "Pass and City Fund"

    init(_ source: PatchIncomeCalculator.Source) {
        switch source {
        case .dailies, .hollowZero, .scratchCard, .checkIn: self = .routine
        case .shiyuDefense, .deadlyAssault: self = .endgame
        case .events, .livestream, .maintenance: self = .events
        case .membershipDaily, .membershipMonochrome, .cityFund: self = .paid
        }
    }
}

struct PullsForecastBreakdown: View {
    let model: PullsBudgetPreview

    var body: some View {
        let budget = model.budget
        let income = PullsBoard.Income(model.context, horizon: budget.horizon, projection: budget.projection,
                                       byHorizon: budget.byHorizon)
        VStack(alignment: .leading, spacing: 12) {
            Text(income.total).publicText(PullsStyle.rowTitle)
            ForEach(income.lines, id: \.self) { line in
                PullsHairline()
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(line.title).publicText(PullsStyle.cardTitle)
                        Text(line.rule).publicText(PullsStyle.detail)
                    }
                    Spacer(minLength: 8)
                    Text(line.amount).publicText(PullsStyle.cardTitle)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

struct PullsForecastDate: View {
    @Binding var horizon: GameDay?
    let model: PullsBudgetPreview

    var body: some View {
        let budget = model.budget
        let clock = model.context.clock
        // DatePicker selects a civil date, which can arrive at midnight before the server reset.
        let reset = TimeInterval(GameClock.resetHour * 3600)
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { presets }
                VStack(alignment: .leading, spacing: 6) { presets }
            }
            DatePicker("Save until", selection: Binding(
                get: { clock.start(of: budget.horizon).addingTimeInterval(-reset) },
                set: { horizon = clock.day(containing: $0.addingTimeInterval(reset)) }
            ), in: clock.start(of: budget.today).addingTimeInterval(-reset)..., displayedComponents: .date)
                .datePickerStyle(.graphical)
                .environment(\.timeZone, model.context.input.region.timeZone)
        }
        .sensoryFeedback(PublicHaptics.selection, trigger: horizon)
    }

    @ViewBuilder private var presets: some View {
        preset("Today", day: model.budget.today)
        if let phase = model.budget.phaseTwo, phase > model.budget.today {
            preset("Phase 2", day: phase)
        }
        if let end = model.budget.patchEnd, end > model.budget.today {
            preset("Patch end", day: end)
        }
    }

    private func preset(_ title: String, day: GameDay) -> some View {
        let selected = day == model.budget.horizon
        return Button(title) { horizon = day }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.small)
            .tint(selected ? PublicColor.white : PublicColor.machined)
            .foregroundStyle(selected ? PublicColor.black : PublicColor.white)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
