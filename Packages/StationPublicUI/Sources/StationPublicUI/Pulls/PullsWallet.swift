import StationCore
import StationDesignKit
import SwiftUI

struct PullsWalletSheet: View {
    @Environment(PublicStation.self) private var station
    var forecastOnly = false
    let preview: (PullsBoard.Simulation?) -> Void

    var body: some View {
        let inputs = station.inputs
        let planner = inputs.archive.plans.planner(of: inputs.uid)
        PullsBudgetEditor(draft: PullsWalletDraft(planner), uid: inputs.uid, forecastOnly: forecastOnly,
                          preview: preview)
            .id(inputs.uid)
    }
}

enum PullsBudgetPage: Hashable {
    case cashback, forecast, date, breakdown

    var title: String {
        switch self {
        case .cashback: "Cashback"
        case .forecast: "Forecast"
        case .date: "Save until"
        case .breakdown: "Reward details"
        }
    }
}

private struct PullsBudgetEditor: View {
    @State var draft: PullsWalletDraft
    let uid: GameUID?
    let forecastOnly: Bool
    let preview: (PullsBoard.Simulation?) -> Void
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss
    @State private var path: [PullsBudgetPage] = []
    @State private var saving = false
    @State private var failed = false

    var body: some View {
        let model = draft.preview(in: station.inputs)
        let forecasting = forecastOnly || path.contains(.forecast)
        let value = model.simulation
        let simulation = draft.wallet == nil ? nil : PullsBoard.Simulation(
            planner: value.planner, currentBudget: value.currentBudget,
            projectedBudget: forecasting ? value.projectedBudget : value.currentBudget)
        NavigationStack(path: $path) {
            page(forecastOnly ? .forecast : nil, model: model, root: true)
                .navigationDestination(for: PullsBudgetPage.self) { destination in
                    page(destination, model: model, root: false)
                }
        }
        .disabled(saving)
        .interactiveDismissDisabled(saving || draft.isDirty)
        .stationEditorPresentation([forecasting ? .custom(ForecastHeight.self) : .custom(BudgetHeight.self)])
        .onChange(of: simulation, initial: true) { _, value in preview(value) }
        .onDisappear { preview(nil) }
        .alert("Couldn’t save changes", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: {
            if case .rejected? = station.writeError {
                Text("Your saved budget changed. Cancel and open this again.")
            } else {
                Text("Check your archive in Settings and try again.")
            }
        }
        .sensoryFeedback(PublicHaptics.failure, trigger: failed) { _, failure in failure }
    }

    private func page(_ destination: PullsBudgetPage?, model: PullsBudgetPreview, root: Bool) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                switch destination {
                case nil:
                    PullsWalletFields(draft: $draft, horizon: model.horizonLabel)
                case .cashback:
                    PullsCashbackFields(draft: $draft, budget: model.budget.byHorizon)
                case .forecast:
                    PullsForecastFields(draft: $draft, model: model)
                case .breakdown:
                    PullsForecastBreakdown(model: model)
                case .date:
                    PullsForecastDate(horizon: $draft.horizon, model: model)
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 12)
            .padding(.bottom, 16)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .scrollBounceBehavior(.basedOnSize)
        .background {
            PublicSurface(shape: .rounded(0), paints: [PublicSurface.sheetGround], shadows: []).ignoresSafeArea()
        }
        .navigationTitle(destination?.title ?? "Budget")
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            if root {
                StationEditorCancel()
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(root && !forecastOnly ? "Save" : "Done") {
                    if root { save() } else if !path.isEmpty { path.removeLast() }
                }
                .buttonStyle(PublicKeyStyle(kind: .lit, height: PublicMetric.keyCompact,
                                            label: PublicType.keyLabel, padding: 16, fillsWidth: false,
                                            phase: saving ? .working : .ready))
                .disabled(root ? draft.wallet == nil : !draft.validSignal)
            }
            .sharedBackgroundVisibility(.hidden)
        }
    }

    private func save() {
        guard !saving else { return }
        if forecastOnly && !draft.isDirty {
            dismiss()
            return
        }
        saving = true
        Task {
            if await draft.save(to: station, for: uid) {
                dismiss()
            } else {
                saving = false
                failed = true
            }
        }
    }
}

// Paper's 509 and 570 pt sheets include the home indicator. Leave the readout above both stops on short phones.
nonisolated private struct BudgetHeight: CustomPresentationDetent {
    static func height(in context: Context) -> CGFloat? {
        min(475, max(220, context.maxDetentValue - 244))
    }
}

nonisolated private struct ForecastHeight: CustomPresentationDetent {
    static func height(in context: Context) -> CGFloat? {
        min(536, max(220, context.maxDetentValue - 244))
    }
}
