import StationCore
import StationDesignKit
import SwiftUI

struct PullsGoalKinds: View {
    @Binding var kind: PullsGoalDraft.Kind

    var body: some View {
        Picker("Pull for", selection: $kind) {
            ForEach(PullsGoalDraft.Kind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .sensoryFeedback(PublicHaptics.segment, trigger: kind)
    }
}

struct PullsGoalEditor: View {
    @State var draft: PullsGoalDraft
    let title: String
    var canChoose = true
    let apply: (PullsGoalDraft) -> Void
    @State private var choosing = false
    @Environment(\.dismiss) private var dismiss
    @Environment(PublicStation.self) private var station

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if canChoose {
                    PullsGoalIdentity(goal: draft) { choosing = true }
                }
                PullsGoalKinds(kind: $draft.kind)
                if draft.kind != .engine {
                    quantity("Agent", copies: $draft.agentCopies, limit: draft.maxAgents, level: draft.lastAgent)
                    PullsHairline()
                }
                if draft.kind != .agent {
                    quantity("W-Engine", copies: $draft.engineCopies, limit: draft.maxEngines, level: draft.lastEngine)
                    PullsHairline()
                }
                if draft.valid {
                    if draft.kind == .both {
                        if draft.agentCopies > 1 {
                            Text("AFTER THE FIRST AGENT").publicText(PullsStyle.kicker)
                            Picker("After the first agent", selection: $draft.priority) {
                                Text("Engine first").tag(PullOrderPreset.engineFirst)
                                Text("Mindscapes first").tag(PullOrderPreset.mindscapesFirst)
                            }
                            .pickerStyle(.segmented)
                            .sensoryFeedback(PublicHaptics.segment, trigger: draft.priority)
                        }
                        preview
                    } else if draft.kind == .engine {
                        Text("Only W-Engine pity applies. This goal won’t include an agent.")
                            .publicText(PullsStyle.detail)
                    }
                } else {
                    Text("This exceeds M6 or W5. Reduce copies or change the goal.").publicText(PullsStyle.detail)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            Button(commitTitle) {
                apply(draft)
                dismiss()
            }
            .buttonStyle(PullsStyle.sheetKey(.lit))
            .disabled(!draft.valid)
            .padding(.horizontal, 22)
            .padding(.bottom, 12)
        }
        .pullsPage(title)
        .navigationDestination(isPresented: $choosing) {
            PullsGoalChooser(engine: draft.kind == .engine, selected: draft.agent) { draft.choose($0) }
        }
    }

    private var commitTitle: String {
        let item = draft.kind == .engine ? "W-Engine " : ""
        return "Use \(draft.count) \(item)\(draft.count == 1 ? "copy" : "copies")"
    }

    private func quantity(_ name: String, copies: Binding<Int>, limit: Int, level: String) -> some View {
        let value = copies.wrappedValue
        let engine = draft.agent.flatMap { station.inputs.catalog.signatureWEngine(of: $0)?.name }
        let caption = value == 1 ? "1 copy reaches \(level)" : "\(value) copies reach \(level)"
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(name) copies").publicText(PullsStyle.rowTitle)
                if name == "W-Engine", draft.kind == .both, let engine {
                    Text("\(engine) · \(level)").publicText(PullsStyle.detail)
                } else {
                    Text(caption).publicText(PullsStyle.detail)
                }
            }
            Spacer(minLength: 0)
            PullsStepKey(symbol: "minus", label: "One fewer \(name) copy", enabled: value > 1, size: 44) {
                copies.wrappedValue = max(1, copies.wrappedValue - 1)
            }
            Text("\(value)").publicText(PullsStyle.walletFigure)
                .publicRoll(number: Double(value))
                .frame(minWidth: 28)
                .accessibilityLabel("\(name) copies, \(value)")
            PullsStepKey(symbol: "plus", label: "One more \(name) copy", enabled: value < limit, size: 44) {
                copies.wrappedValue = min(limit, copies.wrappedValue + 1)
            }
        }
        .frame(minHeight: 58)
    }

    private var preview: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(Array(draft.levels.enumerated()), id: \.element) { index, copy in
                    let engine = copy.isEngine
                    if index > 0 {
                        Image(systemName: "chevron.right").foregroundStyle(PublicColor.detail)
                    }
                    PullsGoalSubject(id: draft.agent, engine: engine, size: 36, imageOnly: true)
                    Text(copy.label).publicText(PullsStyle.cardTitle.colored(PullsStyle.green))
                }
            }
            .padding(12)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .publicSurface(.well(radius: 16))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pull order, \(draft.levels.map(\.label).joined(separator: ", "))")
    }
}

private extension PullTarget.Copy {
    var isEngine: Bool {
        if case .wEngine = self { return true }
        return false
    }

    var label: String {
        switch self {
        case .mindscape(let level): "M\(level)"
        case .wEngine(let level): "W\(level)"
        }
    }
}
