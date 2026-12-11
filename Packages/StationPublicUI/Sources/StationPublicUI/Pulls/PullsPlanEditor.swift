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
    @State private var stickerLabel = ""
    @State private var mindscape: Int? = 0
    @State private var engine: Int?
    @State private var generic: Bool
    @State private var targetAgent: AgentID?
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
        if case .riduStroll(_, let label) = avatar { _stickerLabel = State(initialValue: label ?? "") }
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
        case .chibi:
            if case .riduStroll(let id, _) = avatar {
                .riduStroll(stickerID: id, customLabel: stickerLabel.trimmedOrNil)
            } else {
                .riduStroll(stickerID: nil, customLabel: stickerLabel.trimmedOrNil)
            }
        }
    }

    var body: some View {
        StationDrawer(.heroPeek, prefersFull: mode != .empty) {
            HStack(spacing: 14) {
                PullsPlanAvatar(avatar: .init(resolvedAvatar, catalog: catalog, stickers: stickers,
                                              remoteArt: station.inputs.remoteArt), size: 78)
                VStack(alignment: .leading, spacing: 8) {
                    StationDrawerHeader(planID == nil ? "New Plan" : "Plan Avatar")
                    TextField(entry == .unreleased ? "Unreleased agent name" : "Plan name", text: $name)
                        .textFieldStyle(.roundedBorder)
                }
            }
            modeTiles
            switch mode {
            case .empty: EmptyView()
            case .catalog: agentPicker
            case .chibi: chibiPicker
            }
            if planID == nil { goalPicker.padding(.bottom, PublicMetric.gutter) }
        } footer: {
            Button(planID == nil ? "Start Plan" : "Save Avatar", action: save)
                .buttonStyle(PullsStyle.sheetKey(.lit))
                .disabled(saving || (planID == nil && mindscape == nil && engine == nil)
                          || (entry == .unreleased && name.trimmedOrNil == nil)
                          || (mode == .catalog && resolvedAvatar == .none))
                .padding(.horizontal, PublicMetric.gutter)
                .padding(.bottom, 8)
        }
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
                    Text(title).publicText(isSelected ? PullsStyle.modeTitleOn : PullsStyle.modeTitle)
                    Text(subtitle).publicText(isSelected ? PullsStyle.modeDetailOn : PullsStyle.modeDetail)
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
                            targetAgent = agent.id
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

    private var chibiPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let stickers, !stickers.packs.isEmpty {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 10) {
                        ForEach(stickers.packs) { pack in
                            ForEach(pack.stickers) { sticker in
                                avatarKey(.riduStroll(stickerID: sticker.id, customLabel: nil),
                                          title: Self.stickerCaption(pack: pack.title, sort: sticker.sort)) {
                                    avatar = .riduStroll(stickerID: sticker.id, customLabel: nil)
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
            TextField("Chibi label (optional)", text: $stickerLabel).textFieldStyle(.roundedBorder)
        }
        .task { await station.loadRiduStroll() }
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
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Generic goals", isOn: $generic).disabled(entry == .unreleased)
            LabeledContent("Agent") {
                Picker("Agent", selection: $mindscape) {
                    Text("No agent").tag(nil as Int?)
                    ForEach(0...6, id: \.self) { Text("M\($0)").tag(Optional($0)) }
                }
                .labelsHidden()
            }
            LabeledContent("W-Engine") {
                Picker("W-Engine", selection: $engine) {
                    Text("No W-Engine").tag(nil as Int?)
                    ForEach(1...5, id: \.self) { Text("W\($0)").tag(Optional($0)) }
                }
                .labelsHidden()
            }
        }
    }

    private func save() {
        let label = entry == .unreleased ? name.trimmedOrNil : nil
        let goals = PullsPlanPreset.goals(agent: generic ? nil : targetAgent, label: label, mindscape: mindscape, engine: engine)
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
