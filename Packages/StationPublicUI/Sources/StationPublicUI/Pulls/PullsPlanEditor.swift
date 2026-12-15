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
        guard mindscape.map(PullTarget.mindscapes.contains) ?? true,
              engine.map(PullTarget.refinements.contains) ?? true else { return [] }
        if let agent {
            let levels = (mindscape.map { "M\($0)" } ?? "") + (engine.map { "W\($0)" } ?? "")
            return TargetPlan(agent: agent, levels)?.targets.map { PullGoal.named($0) } ?? []
        }
        let agents = mindscape.map { end in
            (0...end).map { PullGoal.generic(channel: .exclusive, label: label, isDuplicate: $0 > 0) }
        } ?? []
        let engines = engine.map { end in
            (1...end).map { _ in PullGoal.generic(channel: .wEngine, label: label.map { "\($0)'s W-Engine" }) }
        } ?? []
        return agents + engines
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
        var mindscape: Int? = 0
        var engine: Int?

        init(entry: PullsPlanEntry, plan: SavedPullPlan?) {
            self.entry = entry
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
            if planID != nil { return name.trimmedOrNil != nil }
            if entry == .unreleased && name.trimmedOrNil == nil { return false }
            return mindscape != nil || engine != nil
        }

        func defaultName(in catalog: PublicCatalog) -> String? {
            guard planID == nil, case .agent(let id) = avatar else { return nil }
            return catalog.agent(id)?.name
        }

        func initialGoals() -> [PullGoal] {
            guard planID == nil else { return [] }
            let target = mode == .catalog && !generic && entry != .unreleased ? agent : nil
            let label = entry == .unreleased ? name.trimmedOrNil : nil
            return PullsPlanPreset.goals(agent: target, label: label, mindscape: mindscape, engine: engine)
        }
    }

    private enum Fold { case identity, targets }
    @State private var draft: Draft
    @State private var expanded: Fold?
    @State private var search = ""
    @FocusState private var searching: Bool
    private var submission = PullsSave()
    @Environment(PublicStation.self) private var station
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(entry: PullsPlanEntry, plan: SavedPullPlan?) {
        _draft = State(initialValue: Draft(entry: entry, plan: plan))
        _expanded = State(initialValue: entry == .catalog || entry == .unreleased ? .identity : nil)
    }

    private var catalog: PublicCatalog { station.inputs.catalog }
    private var stickers: RiduStrollCatalog? { station.inputs.companion.riduStroll }
    private var creating: Bool { draft.planID == nil }

    var body: some View {
        let preview = PullsBoard.Avatar(draft.avatar, catalog: catalog, stickers: stickers,
                                        remoteArt: station.inputs.remoteArt)
        let choosingAgent = draft.mode == .catalog && draft.agent == nil
        let avatarTitle = choosingAgent ? "Choose an agent" : (draft.avatar == .none ? "None" : preview.title)
        StationDrawer(.heroPeek, prefersFull: expanded == .identity && draft.mode != .empty,
                      dismissDisabled: submission.running) {
            StationDrawerHeader(creating ? "New Plan" : "Edit Plan")
            HStack(spacing: 14) {
                Button { toggle(.identity) } label: {
                    PullsPlanAvatar(avatar: preview, size: 72)
                        .id(preview.art)
                        .transition(.opacity)
                        .animation(PublicMotion.light, value: preview.art)
                        .publicPop(.chipPop, trigger: preview.art)
                }
                .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
                .accessibilityLabel("Change avatar, \(preview.title)")
                VStack(alignment: .leading, spacing: 5) {
                    Text("PLAN NAME").publicText(PullsStyle.kicker)
                    TextField(namePrompt, text: $draft.name)
                        .accessibilityLabel("Plan name")
                        .submitLabel(.done)
                        .textFieldStyle(.plain)
                        .publicText(PullsStyle.rowTitle)
                        .padding(.horizontal, 12)
                        .frame(minHeight: PublicMetric.tap)
                        .publicSurface(.well(radius: PublicRadius.well))
                }
            }
            VStack(spacing: 0) {
                fold(.identity, title: creating ? "Agent or chibi" : "Avatar", value: avatarTitle)
                if expanded == .identity {
                    identityPicker.transition(.opacity)
                }
                if creating {
                    PullsHairline()
                    fold(.targets, title: "Targets", value: targetSummary)
                    if expanded == .targets {
                        goalPicker.transition(.opacity)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .publicSurface(.drawerGroup(radius: PublicRadius.slab))
            if !creating {
                Text("Changing the name or avatar keeps your targets and progress.")
                    .publicText(PullsStyle.detail)
            }
        } footer: {
            Button(submission.running ? "Saving…" : (creating ? "Start Plan" : "Save Changes"), action: save)
                .buttonStyle(PullsStyle.sheetKey(.lit, working: submission.running))
                .disabled(submission.running || !draft.canSave)
                .padding(.horizontal, PublicMetric.gutter)
                .padding(.bottom, 8)
        }
        .pullsSaveFeedback(submission)
        .sensoryFeedback(PublicHaptics.selection, trigger: draft.agent)
        .sensoryFeedback(PublicHaptics.selection, trigger: draft.stickerID)
        .sensoryFeedback(PublicHaptics.selection, trigger: draft.mindscape)
        .sensoryFeedback(PublicHaptics.selection, trigger: draft.engine)
    }

    private var namePrompt: String {
        if draft.entry == .unreleased { return "Unreleased agent name" }
        return draft.defaultName(in: catalog) ?? (creating ? "Optional" : "Plan name")
    }

    private var targetSummary: String {
        let levels = [draft.mindscape.map { "M\($0)" }, draft.engine.map { "W\($0)" }].compactMap { $0 }
        return levels.isEmpty ? "Choose a target" : levels.joined(separator: " + ")
    }

    private func toggle(_ fold: Fold) {
        withAnimation(PublicMotion.unlessReduced(TodayMotion.pace(PublicMotion.deckMorph), reduceMotion)) {
            expanded = expanded == fold ? nil : fold
        }
    }

    private func fold(_ fold: Fold, title: String, value: String) -> some View {
        Button { toggle(fold) } label: {
            HStack(spacing: 8) {
                Text(title).publicText(PullsStyle.rowTitle).layoutPriority(1)
                Spacer(minLength: 4)
                Text(value).publicText(PullsStyle.detail).lineLimit(1)
                    .contentTransition(fold == .targets && !reduceMotion ? .numericText() : .opacity)
                    .animation(PublicMotion.reducedToFade(PublicMotion.number, reduceMotion), value: value)
                Image(systemName: "chevron.down")
                    .fixedPublicFont(.symbol(12, .semibold))
                    .foregroundStyle(PublicColor.muted)
                    .rotationEffect(.degrees(expanded == fold ? 180 : 0))
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 48)
            .contentShape(.rect)
        }
        .buttonStyle(EventsPressStyle(feel: PublicHaptics.glassKey))
        .accessibilityLabel(title)
        .accessibilityValue("\(value), \(expanded == fold ? "expanded" : "collapsed")")
    }

    private var identityPicker: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Avatar", selection: $draft.mode) {
                Text("None").tag(Mode.empty)
                Text("Agent").tag(Mode.catalog)
                Text("Chibi").tag(Mode.chibi)
            }
            .pickerStyle(.segmented)
            .sensoryFeedback(PublicHaptics.segment, trigger: draft.mode)
            switch draft.mode {
            case .empty: EmptyView()
            case .catalog: agentPicker
            case .chibi: chibiPicker
            }
        }
        .padding(.bottom, 12)
        .animation(PublicMotion.unlessReduced(TodayMotion.pace(PublicMotion.deckMorph), reduceMotion), value: draft.mode)
    }

    private var agentPicker: some View {
        let query = search.trimmedOrNil
        let agents = catalog.agents.filter { agent in
            agent.rarity == .s && (query.map {
                agent.name.localizedStandardContains($0) || agent.fullName.localizedStandardContains($0)
            } ?? true)
        }.sorted { $0.name < $1.name }
        return VStack(alignment: .leading, spacing: 8) {
            TextField("Find an agent", text: $search)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .focused($searching)
            if agents.isEmpty {
                Text("No matching S-rank agents.").publicText(PullsStyle.detail)
            } else {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 10) {
                        ForEach(agents, id: \.id) { agent in
                            avatarKey(.agent(agent.id), title: agent.name, selected: draft.agent == agent.id) {
                                searching = false
                                draft.agent = agent.id
                            }
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
            if creating && draft.entry != .unreleased && draft.agent != nil {
                Toggle("Use generic targets", isOn: $draft.generic).publicText(PullsStyle.body)
            }
        }
    }

    static func stickerCaption(pack: String, sort: Int) -> String {
        let shortTitle = pack.replacing(/^Zenless Zone Zero\s+/, with: "")
            .replacing(/^Ridu Stroll\s+(?:Sticker\s+)?/, with: "")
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
                Text("Ridu Stroll is unavailable. You can save the silhouette.")
                    .publicText(PullsStyle.detail)
            }
            TextField("Chibi label (optional)", text: $draft.stickerLabel).textFieldStyle(.roundedBorder)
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

    private var goalPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent("Agent") {
                Picker("Agent", selection: $draft.mindscape) {
                    Text("No agent").tag(nil as Int?)
                    ForEach(PullTarget.mindscapes, id: \.self) { Text("M\($0)").tag(Optional($0)) }
                }
                .labelsHidden()
            }
            LabeledContent("W-Engine") {
                Picker("W-Engine", selection: $draft.engine) {
                    Text("No W-Engine").tag(nil as Int?)
                    ForEach(PullTarget.refinements, id: \.self) { Text("W\($0)").tag(Optional($0)) }
                }
                .labelsHidden()
            }
        }
    }

    private func save() {
        let name = draft.name.trimmedOrNil ?? draft.defaultName(in: catalog) ?? ""
        let goals = draft.initialGoals()
        submission.run {
            await station.savePlan(id: draft.planID, name: name, goals: goals, avatar: draft.avatar)
        }
    }
}

private extension String {
    var trimmedOrNil: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
