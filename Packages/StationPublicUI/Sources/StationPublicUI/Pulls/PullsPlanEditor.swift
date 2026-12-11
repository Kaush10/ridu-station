import StationCore
import StationDesignKit
import SwiftUI

struct PullsPlanPreset: Hashable, Identifiable {
    let title: String
    let mindscape: Int
    let engine: Int?
    var id: String { title }

    static let quick = [
        Self(title: "1 Agent", mindscape: 0, engine: nil),
        Self(title: "M0+W1", mindscape: 0, engine: 1),
        Self(title: "M2+W1", mindscape: 2, engine: 1),
    ]

    static func goals(agent: AgentID?, label: String?, mindscape: Int?, engine: Int?) -> [PullGoal] {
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

    let entry: PullsPlanEntry
    @State private var mode: Mode
    @State private var avatar: PlanAvatar
    @State private var name: String
    @State private var search = ""
    @State private var showAllStickers = false
    @State private var preview: PullsBoard.Odds.Marker?
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var mindscape: Int? = 0
    @State private var engine: Int?
    @State private var generic: Bool
    @State private var saving = false
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss

    init(entry: PullsPlanEntry, plan: SavedPullPlan?) {
        self.entry = entry
        let avatar = plan?.avatar ?? .none
        _avatar = State(initialValue: avatar)
        _mode = State(initialValue: Mode(entry, avatar: avatar))
        _name = State(initialValue: plan?.name ?? "")
        _generic = State(initialValue: entry == .unreleased)
    }

    private var planID: UUID? {
        if case .edit(let id) = entry { return id }
        return nil
    }

    private var catalog: PublicCatalog { station.inputs.catalog }
    private var stickers: RiduStrollCatalog? { station.inputs.companion.riduStroll }

    private var resolvedAvatar: PlanAvatar {
        switch mode {
        case .empty: .none
        case .catalog:
            if case .agent = avatar { avatar } else { .none }
        case .chibi: chibiPreview
        }
    }

    private var targetAgent: AgentID? {
        guard !generic, case .agent(let id) = resolvedAvatar else { return nil }
        return id
    }

    private var goals: [PullGoal] {
        PullsPlanPreset.goals(agent: targetAgent, label: mode == .chibi ? name.trimmedOrNil : nil,
                              mindscape: mindscape, engine: engine)
    }

    private struct PreviewInput: Equatable {
        let simulation: PullsBoard.Simulation
        let agent: AgentID?
        let mindscape: Int?
        let engine: Int?
    }

    var body: some View {
        let board = station.pullsBoard()
        StationDrawer(.fitted, spacing: 0) {
            header
                .task(id: PreviewInput(simulation: board.simulation, agent: targetAgent, mindscape: mindscape, engine: engine)) {
                    guard planID == nil else { return }
                    preview = nil
                    var planner = board.simulation.planner
                    planner.createPlan(name: name, goals: goals)
                    let budget = board.simulation.currentBudget
                    let simulation = PullsBoard.Simulation(planner: planner, currentBudget: budget, projectedBudget: budget)
                    if let report = await simulation.run(), !Task.isCancelled {
                        preview = .init(title: "NOW", report: report.current, includeCashback: planner.cashbackEnabled)
                    }
                }
            caption("CRT AVATAR")
            modeTiles
            switch mode {
            case .empty: EmptyView()
            case .catalog: agentPicker.padding(.top, 12)
            case .chibi: chibiPicker.padding(.top, 12)
            }
            caption(planID == nil ? "AGENT NAME" : "PLAN NAME")
            nameField
            if planID == nil {
                caption("GOAL", detail: board.dials.map { "\($0.title) \($0.pity)/\($0.hardPity)" }.joined(separator: " · "))
                goalPicker
            }
            Button(planID == nil ? "Create Plan" : "Save Avatar", action: save)
                .buttonStyle(PullsStyle.sheetKey(.lit))
                .disabled(saving || (planID == nil && mindscape == nil && engine == nil)
                          || (entry == .unreleased && name.trimmedOrNil == nil)
                          || (mode == .catalog && resolvedAvatar == .none))
                .padding(.top, 16)
        }
        .task {
            if stickers == nil && station.inputs.remoteArt { await station.loadRiduStroll() }
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            PullsPlanAvatar(avatar: .init(resolvedAvatar, catalog: catalog, stickers: stickers,
                                          remoteArt: station.inputs.remoteArt), size: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text(planID == nil ? "New plan" : "Plan Avatar")
                    .publicText(PublicTextStyle(22, .bold, tracking: -0.01, color: PullsStyle.scopeInk))
                    .accessibilityAddTraits(.isHeader)
                if let preview {
                    let levels = [mindscape.map { "M\($0)" }, engine.map { "W\($0)" }].compactMap { $0 }.joined(separator: " + ")
                    let title = [name.trimmedOrNil, levels].compactMap { $0 }.joined(separator: " · ")
                    let odds = Text(PullsFormat.odds(preview.probability)).fontWeight(.semibold)
                        .foregroundStyle(PullsStyle.color(preview.verdict.tone))
                    Text("\(title) · \(odds) on \(preview.budgetLabel)")
                        .publicText(PullsStyle.detail)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 4)
    }

    private func caption(_ title: String, detail: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).publicText(PublicTextStyle(12, .semibold, tracking: 0.06, color: PullsStyle.modeDetailOn.color))
                .fixedSize()
            if let detail {
                Spacer(minLength: 4)
                Text(detail).publicText(PullsStyle.muted).multilineTextAlignment(.trailing)
            }
        }
        .padding(EdgeInsets(top: 18, leading: 6, bottom: 8, trailing: 6))
    }

    private var nameField: some View {
        HStack(spacing: 10) {
            TextField(mode == .chibi ? "Unreleased agent name" : "Plan name", text: $name)
                .submitLabel(.done)
                .textFieldStyle(.plain)
                .publicText(PullsStyle.menuLabel)
            if mode == .chibi {
                Text("UNRELEASED")
                    .publicText(PublicTextStyle(10, .semibold, tracking: 0.06, color: PullsStyle.menuChevron))
                    .padding(.horizontal, 8)
                    .frame(minHeight: 22)
                    .publicSurface(.glassTile(shape: .rounded(6)))
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .frame(minHeight: 48)
        .publicSurface(.glassGroup(shape: .rounded(18)))
    }

    /// The three avatar sources as glass tiles, each with a CRT preview of what it would show.
    private var modeTiles: some View {
        HStack(spacing: 8) {
            modeTile(.empty, title: "Empty +", subtitle: "Generic", preview: .none)
            modeTile(.catalog, title: "Catalog", subtitle: "Agent face", preview: catalogPreview)
            modeTile(.chibi, title: "Chibi", subtitle: "Unreleased", preview: chibiPreview)
        }
        .sensoryFeedback(.selection, trigger: mode)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Avatar")
    }

    /// The chosen agent, or the first the agent picker lists.
    private var catalogPreview: PlanAvatar {
        if case .agent = avatar { return avatar }
        let first = catalog.agents.filter { $0.rarity == .s }.min { $0.name < $1.name }
        return first.map { .agent($0.id) } ?? .none
    }

    /// The chosen sticker, or the first Ridu Stroll sticker once the catalog loads.
    private var chibiPreview: PlanAvatar {
        if case .riduStroll = avatar { return avatar }
        return .riduStroll(stickerID: stickers?.packs.first?.stickers.first?.id, customLabel: nil)
    }

    private func modeTile(_ tile: Mode, title: String, subtitle: String, preview: PlanAvatar) -> some View {
        let isSelected = mode == tile
        return Button { mode = tile } label: {
            VStack(spacing: 8) {
                PullsPlanAvatar(avatar: .init(preview, catalog: catalog, stickers: stickers,
                                               remoteArt: station.inputs.remoteArt), size: 48)
                    .accessibilityHidden(true)
                VStack(spacing: 1) {
                    Text(title).publicText(isSelected ? PullsStyle.modeTitleOn : PullsStyle.modeTitle).pullsLineBox(16, maxScale: 1.3)
                    Text(subtitle).publicText(isSelected ? PullsStyle.modeDetailOn : PullsStyle.modeDetail).pullsLineBox(14, maxScale: 1.3)
                }
                .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(EdgeInsets(top: 12, leading: 6, bottom: 10, trailing: 6))
            .background {
                PublicSurface(shape: .rounded(18), paints: [.solid(isSelected ? PullsStyle.modeTileOn : PullsStyle.modeTile)],
                              shadows: [isSelected ? .inset(0, 0, 0, 1.5, 0xFFFFFF59) : .inset(0, 0, 0, 1, 0xFFFFFF14)])
            }
            .overlay(alignment: .topTrailing) {
                if isSelected {
                    Image(systemName: "checkmark")
                        .fixedPublicFont(.symbol(9, .bold))
                        .foregroundStyle(PullsStyle.modeCheck)
                        .frame(width: 18, height: 18)
                        .background(PullsStyle.scopeInk, in: .circle)
                        .padding(8)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var agentPicker: some View {
        let agents = catalog.agents.filter {
            $0.rarity == .s && (search.isEmpty || $0.name.localizedCaseInsensitiveContains(search))
        }.sorted { $0.name < $1.name }
        return VStack(alignment: .leading, spacing: 8) {
            TextField("Find an agent", text: $search).textFieldStyle(.roundedBorder)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(agents, id: \.id) { agent in
                        avatarKey(.agent(agent.id), title: agent.name) {
                            avatar = .agent(agent.id)
                            if name.trimmedOrNil == nil { name = agent.name }
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    static func stickerCaption(pack: String, sort: Int) -> String {
        let shortTitle = pack.replacing(/^Zenless Zone Zero\s+/, with: "")
            .replacing(/^Ridu Stroll\s+(?:Sticker\s+)?/, with: "")
        return "\(shortTitle) · \(sort + 1)"
    }

    private var selectedStickerID: String? {
        if case .riduStroll(let id, _) = resolvedAvatar { return id }
        return nil
    }

    @ViewBuilder private var chibiPicker: some View {
        let items = stickers?.packs.flatMap { pack in
            pack.stickers.map { ($0, Self.stickerCaption(pack: pack.title, sort: $0.sort)) }
        } ?? []
        if !items.isEmpty && station.inputs.remoteArt {
            let hasMore = items.count > 6 && !showAllStickers
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 10) {
                ForEach(items.prefix(hasMore ? 5 : items.count), id: \.0.id) { sticker, label in
                    let kind = PlanAvatar.riduStroll(stickerID: sticker.id, customLabel: nil)
                    let selected = sticker.id == selectedStickerID
                    Button { avatar = kind } label: {
                        PublicRemoteImage(station.inputs.remoteArt ? sticker.imageURL : nil, focus: .top, fit: true)
                            .frame(width: 58, height: 58)
                            .frame(width: selected ? 42 : 44, height: selected ? 42 : 44)
                            .background(selected ? PullsStyle.screenGlow : PullsStyle.tapeWell)
                            .clipShape(.circle)
                            .frame(width: 46, height: 46)
                            .background(selected ? PullsStyle.scopeInk : PullsStyle.modeTileOn, in: .circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(label)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                if hasMore {
                    Button("+\(items.count - 5)") { showAllStickers = true }
                        .publicText(PullsStyle.detail)
                        .frame(width: 46, height: 46)
                        .publicSurface(.glassTile(shape: .rounded(23)))
                }
            }
        } else if station.inputs.companion.isLoadingRiduStroll {
            ProgressView()
        }
    }

    private func avatarKey(_ kind: PlanAvatar, title: String, select: @escaping () -> Void) -> some View {
        Button(action: select) {
            VStack(spacing: 5) {
                PullsPlanAvatar(avatar: .init(kind, catalog: catalog, stickers: stickers,
                                               remoteArt: station.inputs.remoteArt), size: 54)
                Text(title).publicText(PullsStyle.caption).lineLimit(1)
            }
            .frame(width: 74)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private var goalPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            goalRow("Agent", options: (0...6).map { .init(value: Optional($0), title: "M\($0)") }, selection: $mindscape)
            goalRow("W-Engine", options: [.init(value: nil, title: "—")]
                    + (1...5).map { .init(value: Optional($0), title: "W\($0)") }, selection: $engine)
            Toggle(isOn: $generic) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Generic").publicText(PublicTextStyle(14, .semibold, color: PullsStyle.scopeMarker))
                    Text("Any featured S-rank · keeps the + avatar").publicText(PullsStyle.muted)
                }
            }
            .disabled(entry == .unreleased)
            .padding(.top, 3)
            .overlay(alignment: .top) { PullsStyle.rule.frame(height: 1) }
        }
        .padding(12)
        .publicSurface(.glassGroup(shape: .rounded(18)))
    }

    private func goalRow(_ title: String, options: [StationSegments<Int?>.Option], selection: Binding<Int?>) -> some View {
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            Text(title).publicText(PullsStyle.modeTitle.colored(PullsStyle.scopeMarker))
                .frame(width: stacked ? nil : 62, alignment: .leading)
            StationSegments(title: title, options: options, selection: selection, style: .goal,
                            deselect: options.contains { $0.value == nil } ? nil : { selection.wrappedValue = nil })
        }
    }

    private func save() {
        let goals = self.goals
        saving = true
        Task {
            await station.savePlan(id: planID, name: name, goals: goals, avatar: resolvedAvatar)
            dismiss()
        }
    }
}

private extension String {
    var trimmedOrNil: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
