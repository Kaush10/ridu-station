import StationCore
import StationDesignKit
import SwiftUI

struct PullsGoalSubject: View {
    let id: AgentID?
    let engine: Bool
    var fallback: String? = nil
    var detail: String? = nil
    var size: CGFloat = 46
    var imageOnly = false
    @Environment(PublicStation.self) private var station

    var body: some View {
        let inputs = station.inputs
        let agent = id.flatMap { inputs.catalog.agent($0) }
        let weapon = id.flatMap { inputs.catalog.signatureWEngine(of: $0) }
        let art = engine ? weapon?.icon : agent?.circleIcon
        let generic = engine ? "Any featured W-Engine" : "Any featured agent"
        let named = agent.map { engine ? "\($0.name)’s W-Engine" : $0.name }
        let title = (engine ? weapon?.name : agent?.name) ?? named ?? fallback ?? generic
        HStack(spacing: 14) {
            if id == nil {
                Image(systemName: imageOnly ? (engine ? "gearshape.fill" : "person.fill") : "plus")
                    .foregroundStyle(PublicColor.detail)
                    .frame(width: size, height: size)
                    .background(PublicColor.ground, in: .circle)
                    .overlay { Circle().strokeBorder(PublicColor.muted, style: StrokeStyle(dash: [2, 2])) }
                    .accessibilityHidden(true)
            } else {
                AgentsPortrait(name: title, art: inputs.remoteArt ? art : nil, attribute: agent?.attribute,
                               radius: size / 2, monogram: 14)
                    .frame(width: size, height: size)
                    .clipShape(.circle)
                    .accessibilityHidden(true)
            }
            if !imageOnly {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).publicText(PullsStyle.rowTitle)
                    if let detail {
                        Text(detail).publicText(PullsStyle.detail)
                    } else if let agent {
                        Text(engine ? "\(agent.name)’s W-Engine" : "\(agent.attribute.rawValue) · \(agent.specialty.rawValue)")
                            .publicText(PullsStyle.detail)
                    } else if id == nil {
                        Text(engine ? "Choose a W-Engine" : "Choose an agent")
                            .publicText(PullsStyle.detail.colored(PullsStyle.green))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct PullsGoalIdentity: View {
    let goal: PullsGoalDraft
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack(spacing: 8) {
                PullsGoalSubject(id: goal.agent, engine: goal.kind == .engine, fallback: goal.label, size: 52)
                if goal.agent != nil {
                    Text("Change").publicText(PullsStyle.cardTitle.colored(PullsStyle.green))
                }
                Image(systemName: "chevron.right").fixedPublicFont(.symbol(17))
                    .foregroundStyle(PublicColor.detail)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

struct PullsGoalChooser: View {
    let engine: Bool
    let selected: AgentID?
    let choose: (AgentID?) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            PullsGoalCatalog(engine: engine, selected: selected) { id in
                choose(id)
                dismiss()
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .pullsPage(engine ? "Choose a W-Engine" : "Choose an agent")
    }
}

struct PullsGoalCatalog: View {
    enum Filter: String, CaseIterable { case all = "All", owned = "Owned", unowned = "Unowned" }

    let engine: Bool
    let selected: AgentID?
    let choose: (AgentID?) -> Void
    @Environment(PublicStation.self) private var station
    @State private var query = ""
    @State private var filter = Filter.all

    private var ids: [AgentID] {
        let catalog = station.inputs.catalog
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if engine {
            return catalog.wEngines.filter { item in
                guard item.rarity == .s, let id = item.signatureAgent else { return false }
                return search.isEmpty || item.name.localizedStandardContains(search)
                    || catalog.agent(id)?.name.localizedStandardContains(search) == true
            }.sorted { $0.name < $1.name }.compactMap(\.signatureAgent)
        }
        let owned = Set(station.inputs.roster?.agents?.value.map(\.id) ?? [])
        return catalog.agents.filter { agent in
            guard agent.rarity == .s, filter == .all || owned.contains(agent.id) == (filter == .owned) else {
                return false
            }
            return search.isEmpty || agent.name.localizedStandardContains(search)
                || agent.fullName.localizedStandardContains(search)
        }.sorted { $0.name < $1.name }.map(\.id)
    }

    var body: some View {
        let results = ids
        LazyVStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").fixedPublicFont(.symbol(17)).foregroundStyle(PublicColor.detail)
                TextField(engine ? "Find a W-Engine" : "Find an agent", text: $query)
                    .textFieldStyle(.plain)
                    .publicText(PublicTextStyle(17))
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                if !query.isEmpty {
                    Button("Clear search", systemImage: "xmark.circle.fill") { query = "" }
                        .labelStyle(.iconOnly)
                        .fixedPublicFont(.symbol(17))
                        .buttonStyle(.plain)
                        .publicHitOutset(horizontal: 10, vertical: 10)
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 46)
            .publicSurface(.well(radius: 23))
            if !engine && station.inputs.roster?.agents != nil {
                Picker("Ownership", selection: $filter) {
                    ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .sensoryFeedback(PublicHaptics.segment, trigger: filter)
                .padding(.top, 14)
            }
            Button { choose(nil) } label: {
                HStack(spacing: 14) {
                    Image(systemName: "checkmark")
                        .fixedPublicFont(.symbol(17, .semibold))
                        .foregroundStyle(PullsStyle.green)
                        .opacity(selected == nil ? 1 : 0)
                        .frame(width: 46)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Decide later").publicText(PullsStyle.rowTitle)
                        Text(engine ? "Any featured W-Engine" : "Any featured agent").publicText(PullsStyle.detail)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 74, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected == nil ? .isSelected : [])
            PullsHairline()
            Text(engine ? "W-ENGINES" : "AGENTS").publicText(PullsStyle.kicker).padding(.vertical, 14)
            if results.isEmpty {
                Text(engine ? "No matching W-Engines." : "No matching agents.").publicText(PullsStyle.detail)
                Button("Clear search") {
                    query = ""
                    filter = .all
                }
                .buttonStyle(.publicKey(.metal, compact: true))
                .padding(.top, 12)
            }
            ForEach(results, id: \.self) { id in
                Button { choose(id) } label: {
                    HStack {
                        PullsGoalSubject(id: id, engine: engine)
                        Image(systemName: selected == id ? "checkmark" : "chevron.right")
                            .fixedPublicFont(.symbol(17, .semibold))
                            .foregroundStyle(selected == id ? PullsStyle.green : PublicColor.detail)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 66)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected == id ? .isSelected : [])
                PullsHairline().padding(.leading, 60)
            }
        }
    }
}
