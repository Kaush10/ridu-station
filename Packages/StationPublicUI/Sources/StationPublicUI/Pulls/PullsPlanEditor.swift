import StationCore
import StationDesignKit
import SwiftUI

struct PullsPlanPreset: Hashable, Identifiable {
    let title: String
    let mindscape: Int
    let engine: Int?
    var id: String { title }

    static let singleAgent = Self(title: "1 Agent", mindscape: 0, engine: nil)
    static let quick = [
        singleAgent,
        Self(title: "M0+W1", mindscape: 0, engine: 1),
        Self(title: "M2+W1", mindscape: 2, engine: 1),
    ]

    static func goals(agent: AgentID?, label: String?, mindscape: Int?, engine: Int?) -> [PullGoal] {
        guard mindscape != nil || engine != nil,
              mindscape.map(PullTarget.mindscapes.contains) ?? true,
              engine.map(PullTarget.refinements.contains) ?? true else { return [] }
        var goal = PullsGoalDraft()
        goal.kind = mindscape == nil ? .engine : engine == nil ? .agent : .both
        goal.agent = agent
        goal.label = label
        goal.agentCopies = (mindscape ?? 0) + 1
        goal.engineCopies = engine ?? 1
        goal.priority = .mindscapesFirst
        return goal.makeGoals()
    }
}

struct PullsPlanEditor: View {
    enum Mode: Hashable {
        case empty, catalog, chibi

        init(_ entry: PullsPlanEntry, avatar: PlanAvatar) {
            switch entry {
            case .catalog: self = .catalog
            case .unreleased: self = .chibi
            case .new, .edit:
                switch avatar {
                case .none: self = .empty
                case .agent: self = .catalog
                case .riduStroll: self = .chibi
                }
            }
        }
    }

    struct Draft {
        let entry: PullsPlanEntry
        var name: String
        var mode: Mode
        var agent: AgentID?
        var stickerID: String?
        var stickerLabel = ""
        var generic = false
        var firstGoal = PullsGoalDraft()
        var goals: [PullGoal]
        let original: SavedPullPlan?

        init(entry: PullsPlanEntry, plan: SavedPullPlan?) {
            self.entry = entry
            original = plan
            goals = plan?.goals ?? []
            name = plan?.name ?? ""
            let avatar = plan?.avatar ?? .none
            mode = Mode(entry, avatar: avatar)
            switch avatar {
            case .none: break
            case .agent(let id): agent = id
            case .riduStroll(let id, let label):
                stickerID = id
                stickerLabel = label ?? ""
            }
        }

        var planID: UUID? {
            if case .edit(let id) = entry { return id }
            return nil
        }

        var avatar: PlanAvatar {
            switch mode {
            case .empty: .none
            case .catalog: agent.map(PlanAvatar.agent) ?? .none
            case .chibi: .riduStroll(stickerID: stickerID, customLabel: stickerLabel.trimmedOrNil)
            }
        }

        var canSave: Bool {
            if mode == .catalog && agent == nil { return false }
            if planID != nil { return name.trimmedOrNil != nil && !goals.isEmpty }
            if entry == .unreleased && name.trimmedOrNil == nil { return false }
            return firstGoal.valid
        }

        func defaultName(in catalog: PublicCatalog) -> String? {
            guard planID == nil, case .agent(let id) = avatar else { return nil }
            return catalog.agent(id)?.name
        }

        var resolvedFirstGoal: PullsGoalDraft {
            var goal = firstGoal
            goal.agent = mode == .catalog && !generic && entry != .unreleased ? agent : nil
            goal.label = entry == .unreleased ? name.trimmedOrNil : nil
            return goal
        }

        func initialGoals() -> [PullGoal] {
            planID == nil ? resolvedFirstGoal.makeGoals() : []
        }

        /// Compare draft fields directly without allocating fresh `PullGoal` UUIDs on every keystroke.
        var isDirty: Bool {
            let start = Draft(entry: entry, plan: original)
            guard name == start.name, avatar == start.avatar, goals == start.goals else { return true }
            if planID == nil {
                return resolvedFirstGoal.goalKinds != start.resolvedFirstGoal.goalKinds
            }
            return false
        }
    }

    private enum Page: Hashable {
        case choose, copies, avatar, reorder, mark(UUID)
        case goal(PullGoal?)

        /// These steps hold their edits until they're applied, out of the draft's sight.
        var holdsEdits: Bool {
            switch self {
            case .copies, .goal, .reorder: true
            case .choose, .avatar, .mark: false
            }
        }
    }

    @Environment(PublicStation.self) private var station
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss
    @State private var draft: Draft
    @State private var path: [Page]
    private var submission = PullsSave()

    init(entry: PullsPlanEntry, plan: SavedPullPlan?) {
        _draft = State(initialValue: Draft(entry: entry, plan: plan))
        _path = State(initialValue: entry == .catalog ? [.choose] : [])
    }

    private var catalog: PublicCatalog { station.inputs.catalog }
    private var stickers: RiduStrollCatalog? { station.inputs.companion.riduStroll }
    private var creating: Bool { draft.planID == nil }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let plan = draft.original {
                    queue(plan)
                } else {
                    newPlan
                }
            }
            .pullsPage(creating ? "New plan" : "Goals")
            .toolbar {
                StationEditorCancel()
                if !creating {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(submission.running ? "Saving…" : "Save", action: save)
                            .buttonStyle(.publicKey(.lit, compact: true))
                            .disabled(!draft.canSave)
                    }
                    .sharedBackgroundVisibility(.hidden)
                }
            }
            .navigationDestination(for: Page.self) { page in
                switch page {
                case .choose:
                    PullsGoalChooser(engine: draft.firstGoal.kind == .engine, selected: draft.resolvedFirstGoal.agent) { id in
                        chooseFirst(id)
                    }
                case .copies:
                    PullsGoalEditor(draft: draft.resolvedFirstGoal, title: "Edit goal", canChoose: draft.entry != .unreleased) { goal in
                        draft.firstGoal = goal
                        if goal.agent != draft.resolvedFirstGoal.agent { chooseFirst(goal.agent) }
                    }
                case .goal(let goal):
                    let edit = PullsGoalDraft(queue: draft.goals, editing: goal,
                                              completed: draft.original?.completedGoals ?? [])
                    PullsGoalEditor(draft: edit, title: goal == nil ? "Add goal" : "Edit goal") { edit in
                        draft.goals = edit.applying(to: draft.goals)
                    }
                case .avatar:
                    avatarEditor
                case .reorder:
                    PullsGoalOrder(goals: draft.goals) { draft.goals = $0 }
                case .mark(let id):
                    PullsMarkPulledSheet(target: nil, goalID: id, pushed: true)
                        .onChange(of: station.libraryPlanner.activePlan) { _, plan in
                            if plan != draft.original { dismiss() }
                        }
                }
            }
        }
        .pullsSaveFeedback(submission)
        .interactiveDismissDisabled(submission.running || draft.isDirty || path.contains(where: \.holdsEdits))
        .stationEditorPresentation(path.isEmpty && !typeSize.isAccessibilitySize ? [.height(creating ? 540 : 620), .large] : [.large])
        .onChange(of: station.inputs.uid) { dismiss() }
    }

    private func chooseFirst(_ id: AgentID?) {
        draft.mode = id == nil ? .empty : .catalog
        draft.agent = id
        draft.generic = false
    }

    private var nameField: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("PLAN NAME").publicText(PullsStyle.kicker)
            HStack(spacing: 10) {
                TextField(namePrompt, text: $draft.name)
                    .accessibilityLabel("Plan name")
                    .submitLabel(.done)
                    .textFieldStyle(.plain)
                    .publicText(PullsStyle.rowTitle)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 46)
                    .publicSurface(.well(radius: 12))
                if !creating || draft.entry == .unreleased || draft.mode != .empty {
                    Button { path.append(.avatar) } label: {
                        PullsPlanAvatar(avatar: .init(draft.avatar, catalog: catalog, stickers: stickers,
                                                       remoteArt: station.inputs.remoteArt), size: 46)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Change plan avatar")
                }
            }
        }
    }

    private var namePrompt: String {
        if draft.entry == .unreleased { return "Unreleased agent name" }
        return draft.defaultName(in: catalog) ?? (creating ? "Optional" : "Plan name")
    }

    private var newPlan: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                nameField
                VStack(alignment: .leading, spacing: 12) {
                    Text("FIRST GOAL").publicText(PullsStyle.kicker)
                    PullsGoalIdentity(goal: draft.resolvedFirstGoal) {
                        path.append(draft.entry == .unreleased ? .avatar : .choose)
                    }
                }
                PullsHairline()
                VStack(alignment: .leading, spacing: 12) {
                    Text("Pull for").publicText(PullsStyle.rowTitle)
                    PullsGoalKinds(kind: $draft.firstGoal.kind)
                    Button { path.append(.copies) } label: {
                        HStack {
                            Text(draft.resolvedFirstGoal.summary).publicText(PullsStyle.cardTitle)
                            Spacer()
                            Text("Edit copies").publicText(PullsStyle.cardTitle, color: PullsStyle.green)
                            Image(systemName: "chevron.right").fixedPublicFont(.symbol(17)).accessibilityHidden(true)
                        }
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(PullsStyle.green)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            Button(submission.running ? "Starting…" : "Start plan", action: save)
                .buttonStyle(PullsStyle.sheetKey(.lit, working: submission.running))
                .disabled(!draft.canSave)
                .padding(.horizontal, 22)
                .padding(.bottom, 12)
        }
    }

    private func queue(_ plan: SavedPullPlan) -> some View {
        let planner = station.libraryPlanner
        let dirty = draft.isDirty
        return List {
            nameField.padding(.top, 12).padding(.bottom, 20).goalListRow()
            HStack {
                Text("PULL ORDER").publicText(PullsStyle.kicker)
                Spacer()
                if draft.goals.count > 1 {
                    Button("Reorder") { path.append(.reorder) }
                        .buttonStyle(.publicKey(.metal, compact: true))
                }
            }
            .frame(minHeight: 44)
            .goalListRow()
            if planner.activePlanID == plan.id, let next = draft.goals.first {
                VStack(spacing: 12) {
                    Button("Record S-rank") { path.append(.mark(next.id)) }
                        .buttonStyle(PullsStyle.sheetKey(.metal))
                        .disabled(dirty)
                    if dirty {
                        Text("Save changes before recording a result.")
                            .publicText(PullsStyle.detail)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.vertical, 8)
                .goalListRow()
            }
            ForEach(draft.goals) { goal in
                Button { path.append(.goal(goal)) } label: {
                    PullsGoalRow(goal: goal, goals: draft.goals, editing: true)
                }
                .buttonStyle(.plain)
                .goalListRow()
                .swipeActions {
                    Button("Remove", systemImage: "trash", role: .destructive) {
                        draft.goals = draft.goals.removing(goal)
                    }
                }
            }
            Button("Add goal", systemImage: "plus") { path.append(.goal(nil)) }
                .buttonStyle(.publicKey(.metal, compact: true))
                .frame(minHeight: 58)
                .goalListRow()
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }

    private var avatarEditor: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                StationSegments(title: "Avatar", options: [
                    .init(value: Mode.empty, title: "None"),
                    .init(value: Mode.catalog, title: "Agent"),
                    .init(value: Mode.chibi, title: "Chibi"),
                ], selection: $draft.mode)
                if creating && draft.entry != .unreleased && draft.mode == .catalog && draft.agent != nil {
                    Toggle("Use generic targets", isOn: $draft.generic).publicText(PullsStyle.rowTitle)
                }
                if draft.mode == .chibi {
                    chibiPicker
                } else if draft.mode == .catalog {
                    PullsGoalCatalog(engine: false, selected: draft.agent) { id in
                        draft.agent = id
                        draft.mode = id == nil ? .empty : .catalog
                    }
                }
            }
            .padding(22)
        }
        .scrollIndicators(.hidden)
        .pullsPage("Plan avatar")
        .sensoryFeedback(PublicHaptics.selection, trigger: draft.stickerID)
    }

    private func save() {
        guard draft.canSave else { return }
        let name = draft.name.trimmedOrNil ?? draft.defaultName(in: catalog) ?? ""
        submission.run {
            if let plan = draft.original {
                return await station.saveGoalChanges(to: plan, name: name, avatar: draft.avatar, goals: draft.goals)
            }
            return await station.savePlan(id: nil, name: name, goals: draft.initialGoals(), avatar: draft.avatar)
        } then: {
            dismiss()
        }
    }

    private static let zzzPrefix = /^Zenless Zone Zero\s+/
    private static let strollPrefix = /^Ridu Stroll\s+(?:Sticker\s+)?/

    static func stickerCaption(pack: String, sort: Int) -> String {
        let shortTitle = pack.replacing(Self.zzzPrefix, with: "")
            .replacing(Self.strollPrefix, with: "")
        return "\(shortTitle) · \(sort + 1)"
    }

    private var chibiPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let stickers, !stickers.packs.isEmpty {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 10) {
                        ForEach(stickers.packs) { pack in
                            ForEach(pack.stickers) { sticker in
                                avatarKey(.riduStroll(stickerID: sticker.id, customLabel: nil),
                                          title: Self.stickerCaption(pack: pack.title, sort: sticker.sort),
                                          selected: draft.stickerID == sticker.id) {
                                    draft.stickerID = sticker.id
                                }
                            }
                        }
                    }
                }
                .scrollIndicators(.hidden)
            } else if station.inputs.companion.isLoadingRiduStroll {
                ProgressView("Loading Ridu Stroll")
            } else {
                Text("Ridu Stroll unavailable. Silhouette still saves.")
                    .publicText(PullsStyle.detail)
            }
            TextField("Chibi label (optional)", text: $draft.stickerLabel)
                .textFieldStyle(.plain)
                .publicText(PullsStyle.rowTitle)
                .padding(12)
                .publicSurface(.well(radius: 12))
        }
        .task { await station.loadRiduStroll() }
    }

    private func avatarKey(_ kind: PlanAvatar, title: String, selected: Bool,
                           select: @escaping () -> Void) -> some View {
        Button(action: select) {
            VStack(spacing: 5) {
                PullsPlanAvatar(avatar: .init(kind, catalog: catalog, stickers: stickers,
                                               remoteArt: station.inputs.remoteArt), size: 54)
                    .overlay(alignment: .bottomTrailing) {
                        if selected { PublicTickFace(.claimed).transition(.opacity) }
                    }
                    .animation(PublicMotion.light, value: selected)
                Text(title).publicText(PullsStyle.caption).lineLimit(1)
            }
            .frame(width: 74)
        }
        .buttonStyle(EventsPressStyle(feel: nil))
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

}

extension String {
    var trimmedOrNil: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
