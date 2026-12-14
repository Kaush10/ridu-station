import StationCore
import StationDesignKit
import SwiftUI

struct PullsTargetChoices: Hashable, Sendable {
    struct Choice: Hashable, Sendable, Identifiable {
        let agent: AgentID
        let name: String
        let detail: String
        let art: URL?
        let attribute: Attribute?
        let nextMindscape: PullTarget?
        let nextWEngine: PullTarget?
        let wEngineName: String?

        var id: AgentID { agent }
    }

    struct Group: Hashable, Sendable {
        let title: String
        let choices: [Choice]
    }

    let groups: [Group]

    init(_ inputs: PublicInputs, query: String = "") {
        let context = PullsContext(inputs, engine: GachaProbabilityEngine())
        let catalog = inputs.catalog
        let queue = context.planner.queue
        func choice(_ agent: CatalogAgent) -> Choice {
            let mindscapes = queue.compactMap { target -> Int? in
                guard target.agent == agent.id, case .mindscape(let level) = target.copy else { return nil }
                return level
            }
            let refinements = queue.compactMap { target -> Int? in
                guard target.agent == agent.id, case .wEngine(let refinement) = target.copy else { return nil }
                return refinement
            }
            let engine = catalog.signatureWEngine(of: agent.id)
            return Choice(agent: agent.id, name: agent.name,
                          detail: "\(agent.attribute.rawValue) \(agent.specialty.rawValue)",
                          art: context.art(agent.portrait), attribute: agent.attribute,
                          nextMindscape: PullTarget(agent: agent.id, copy: .mindscape((mindscapes.max() ?? -1) + 1)),
                          nextWEngine: engine == nil ? nil
                              : PullTarget(agent: agent.id, copy: .wEngine(refinement: (refinements.max() ?? 0) + 1)),
                          wEngineName: engine?.name)
        }
        func featured(_ phase: SignalBannerSchedule.Phase?) -> [CatalogAgent] {
            (phase?.banners ?? []).filter { $0.channel == .exclusive }
                .compactMap { $0.featuredS.first.flatMap(catalog.agent(named:)) }
        }
        let now = featured(context.schedule.current), next = featured(context.schedule.next)
        let shown = Set((now + next).map(\.id))
        let rest = catalog.agents.filter { $0.rarity == .s && !shown.contains($0.id) }.sorted { $0.name < $1.name }
        let matches: (CatalogAgent) -> Bool = { agent in
            query.isEmpty || agent.name.localizedStandardContains(query) || agent.fullName.localizedStandardContains(query)
        }
        groups = [
            Group(title: "On now", choices: now.filter(matches).map(choice)),
            Group(title: "Next phase", choices: next.filter(matches).map(choice)),
            Group(title: "All S-rank agents", choices: rest.filter(matches).map(choice)),
        ].filter { !$0.choices.isEmpty }
    }
}

/// A sheet stays open with its edits intact if the archive write fails.
struct PullsSave: DynamicProperty {
    @Environment(\.dismiss) private var dismiss
    @State private(set) var running = false
    @State var failed = false

    func run(_ write: @escaping @MainActor () async -> Bool) {
        guard !running else { return }
        running = true
        Task {
            if await write() {
                dismiss()
            } else {
                running = false
                failed = true
            }
        }
    }
}

extension View {
    func pullsSaveFeedback(_ save: PullsSave) -> some View {
        disabled(save.running)
            .alert("Couldn’t save changes", isPresented: save.$failed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Check your archive in Settings and try again.")
            }
            .sensoryFeedback(PublicHaptics.failure, trigger: save.failed) { _, failed in failed }
    }
}

struct PullsAddTargetSheet: View {
    private var save = PullsSave()
    @State private var query = ""
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let choices = PullsTargetChoices(station.inputs, query: query)
        StationModal("Add target", isDirty: save.running) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(choices.groups, id: \.self) { group in
                        PullsSectionHeader(group.title)
                        VStack(spacing: 0) {
                            ForEach(Array(group.choices.enumerated()), id: \.element) { index, choice in
                                if index > 0 { PullsHairline().padding(.leading, 52) }
                                PullsChoiceRow(choice: choice) { target in
                                    save.run {
                                        await station.addTarget(target)
                                        return station.inputs.archive.plans.planner(of: station.inputs.uid).queue.contains(target)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 14)
                        .publicSurface(.slab())
                    }
                    if choices.groups.isEmpty {
                        Text("No S-rank agent matches “\(query)”.").publicText(PullsStyle.detail)
                    }
                }
                .padding(EdgeInsets(top: 16, leading: PublicMetric.gutter, bottom: 24, trailing: PublicMetric.gutter))
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            #if os(iOS)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find an agent")
            #else
            .searchable(text: $query, prompt: "Find an agent")
            #endif
        } leading: {
            Button(role: .cancel) { dismiss() }
        } trailing: {
            if save.running { PublicLoadingIndicator("Adding target") }
        }
        .pullsSaveFeedback(save)
    }
}

private struct PullsChoiceRow: View {
    let choice: PullsTargetChoices.Choice
    let add: (PullTarget) -> Void
    @State private var picks = 0

    var body: some View {
        Menu {
            if let mindscape = choice.nextMindscape {
                Button(title(mindscape), systemImage: "person.fill") { pick(mindscape) }
            }
            if let engine = choice.nextWEngine, let name = choice.wEngineName {
                Button("\(name) · \(engine.description)", systemImage: "seal.fill") { pick(engine) }
            }
        } label: {
            HStack(spacing: 12) {
                AgentsPortrait(name: choice.name, art: choice.art, attribute: choice.attribute, radius: 10,
                               monogram: 13)
                    .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 1) {
                    Text(choice.name).publicText(PullsStyle.cardTitle)
                    Text(choice.detail).publicText(PullsStyle.muted)
                }
                Spacer(minLength: 8)
                Image(systemName: "plus.circle")
                    .fixedPublicFont(.symbol(18, .regular))
                    .foregroundStyle(PublicColor.muted)
            }
            .padding(.vertical, 10)
            .contentShape(.rect)
        }
        .menuOrder(.fixed)
        .disabled(choice.nextMindscape == nil && choice.nextWEngine == nil)
        .sensoryFeedback(PublicHaptics.selection, trigger: picks)
    }

    private func pick(_ target: PullTarget) {
        picks += 1
        add(target)
    }

    private func title(_ target: PullTarget) -> String {
        guard case .mindscape(let level) = target.copy else { return target.description }
        return level == 0 ? choice.name : "\(choice.name) · M\(level)"
    }
}

struct PullsWalletSheet: View {
    private var save = PullsSave()
    @Environment(PublicStation.self) private var station
    @Environment(\.dismiss) private var dismiss
    @State private var polychromes = 0
    @State private var encrypted = 0
    @State private var master = 0
    @State private var boopons = 0
    @State private var initialValues = (0, 0, 0, 0)

    private var isDirty: Bool {
        (polychromes, encrypted, master, boopons) != initialValues
    }

    var body: some View {
        StationModal("Wallet", detents: [.medium, .large], isDirty: isDirty || save.running) {
            Form {
                Section {
                    field("Polychromes", $polychromes) { PolychromeGlyph() }
                    field("Encrypted Master Tapes", $encrypted) { PullsTapeGlyph(encrypted: true) }
                    field("Master Tapes", $master) { PullsTapeGlyph(encrypted: false) }
                    field("Boopons", $boopons) { PullsBooponGlyph() }
                } footer: {
                    Text("Limited pulls: \(PullWallet(polychromes: max(0, polychromes), encryptedMasterTapes: max(0, encrypted))?.limitedPulls ?? 0)")
                }
                .listRowBackground(PublicColor.white.opacity(0.04))
            }
            .scrollContentBackground(.hidden)
        } leading: {
            Button(role: .cancel) { dismiss() }
        } trailing: {
            if save.running {
                PublicLoadingIndicator("Saving wallet")
            } else {
                let wallet = PullWallet(polychromes: polychromes, encryptedMasterTapes: encrypted,
                                        masterTapes: master, boopons: boopons)
                Button("Save", role: .confirm) {
                    guard let wallet else { return }
                    save.run { await station.setWallet(wallet) }
                }
                .disabled(wallet == nil)
            }
        }
        .pullsSaveFeedback(save)
        .sensoryFeedback(PublicHaptics.metalKey, trigger: save.running) { _, running in running }
        .onAppear {
            guard let wallet = station.inputs.archive.plans.planner(of: station.inputs.uid).wallet else {
                initialValues = (0, 0, 0, 0)
                return
            }
            polychromes = wallet.polychromes
            encrypted = wallet.encryptedMasterTapes
            master = wallet.masterTapes
            boopons = wallet.boopons
            initialValues = (wallet.polychromes, wallet.encryptedMasterTapes, wallet.masterTapes, wallet.boopons)
        }
    }

    private func field<Glyph: View>(_ title: String, _ value: Binding<Int>, @ViewBuilder glyph: () -> Glyph)
        -> some View {
        HStack(spacing: 12) {
            glyph().frame(width: 24, height: 24)
            Text(title).publicText(PullsStyle.body)
            Spacer(minLength: 8)
            TextField(title, value: value, format: .number)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .multilineTextAlignment(.trailing)
                .publicText(PullsStyle.incomeAmount)
                .frame(maxWidth: 120)
        }
    }
}
