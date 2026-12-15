import Foundation
import StationCore

nonisolated struct PullSyncReceipt: Hashable, Sendable {
    let uid: GameUID
    let count: Int
}

extension PublicStation {
    @discardableResult
    func updatePlanner(_ change: @escaping @Sendable (inout PullPlanner, Date) -> Void) async -> Bool {
        if store == nil {
            await openArchiveIfNeeded()
            guard store != nil else { return false }
        }
        let uid = inputs.uid
        let now = services.now()
        return await write { archive in archive.plans.update(for: uid) { change(&$0, now) } }
    }

    func stepPity(on channel: SignalChannel, by step: Int) async {
        let hard = GachaProbabilityEngine().model(for: channel).hardPity
        await updatePlanner { planner, now in
            let pity = planner.pity(on: channel)
            let pulls = min(max(0, pity.pulls + step), hard - 1)
            guard pulls != pity.pulls else { return }
            planner.setPity(GachaPity(pulls: pulls, guaranteed: pity.guaranteed), on: channel, at: now)
        }
    }

    func toggleGuarantee(on channel: SignalChannel) async {
        await updatePlanner { planner, now in
            let pity = planner.pity(on: channel)
            planner.setPity(GachaPity(pulls: pity.pulls, guaranteed: !pity.guaranteed), on: channel, at: now)
        }
    }

    @discardableResult
    func setWallet(_ wallet: PullWallet) async -> Bool {
        await updatePlanner { planner, now in planner.setWallet(wallet, at: now) }
    }

    func addPolychromesToWallet(_ amount: Int) async -> Bool {
        guard amount > 0 else { return false }
        return await updatePlanner { planner, now in
            let current = planner.wallet ?? .empty
            if let updated = current.adding(polychromes: amount, encryptedMasterTapes: 0) {
                planner.setWallet(updated, at: now)
            }
        }
    }

    func setIncome(_ plan: PatchIncomeCalculator.Plan) async {
        await updatePlanner { planner, _ in planner.income = plan }
    }

    func setHorizon(_ day: GameDay) async {
        await updatePlanner { planner, _ in planner.horizon = day }
    }

    func setForecastHorizon(_ day: GameDay, planID: UUID?) async {
        await updatePlanner { planner, now in
            if let planID {
                planner.setHorizonOverride(day, for: planID, at: now)
            } else {
                planner.horizon = day
            }
        }
    }

    /// Starts and selects a plan without an agent. The default is one featured S-rank.
    @discardableResult
    func startGenericPlan(_ preset: PullsPlanPreset = .singleAgent) async -> Bool {
        let goals = PullsPlanPreset.goals(agent: nil, label: nil, mindscape: preset.mindscape, engine: preset.engine)
        return await savePlan(id: nil, name: preset.title, goals: goals, avatar: .none)
    }

    @discardableResult
    func savePlan(id: UUID?, name: String, goals: [PullGoal], avatar: PlanAvatar) async -> Bool {
        guard let id else {
            guard !goals.isEmpty else { return false }
            return await updatePlanner { planner, now in
                planner.createPlan(name: name, goals: goals, avatar: avatar, at: now)
            }
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let saved = await updatePlanner { planner, now in
            planner.updatePlanIdentity(id, name: name, avatar: avatar, at: now)
        }
        guard saved else { return false }
        return inputs.archive.plans.planner(of: inputs.uid).activePlans.contains {
            $0.id == id && $0.name == trimmed && $0.avatar == avatar
        }
    }

    func selectPlan(_ id: UUID) async {
        await updatePlanner { planner, _ in planner.selectPlan(id) }
    }

    func archivePlan(_ id: UUID) async {
        let catalog = inputs.catalog
        await updatePlanner { planner, now in planner.archivePlan(id: id, at: now, catalog: catalog) }
    }

    func markPulled(goalID: UUID, pityAtPull: Int) async {
        await updatePlanner { planner, now in
            try? planner.markPulled(goalID: goalID, pityAtPull: pityAtPull, at: now)
        }
    }

    func addTarget(_ target: PullTarget) async {
        await updatePlanner { planner, _ in planner.add(target) }
    }

    func removeTargets(_ targets: [PullTarget]) async {
        await updatePlanner { planner, _ in targets.forEach { planner.remove($0) } }
    }

    func moveTargets(fromOffsets source: IndexSet, toOffset destination: Int) async {
        await updatePlanner { planner, _ in planner.move(fromOffsets: source, toOffset: destination) }
    }

    func markPulled(_ target: PullTarget, pityAtPull: Int) async {
        await updatePlanner { planner, now in try? planner.markPulled(target, pityAtPull: pityAtPull, at: now) }
    }

    func importPulls(_ pastedLink: String) {
        guard !pullImport.isReading, !isSavingPullImport else { return }
        pullImportTask?.cancel()
        let importer = SignalSearchImporter(session: services.session, now: services.now)
        pullImport = pullImport.on(.youPaste(PullImportFlow.Pasted(pastedLink)))
        pullImportTask = Task { [weak self] in
            await self?.openArchiveIfNeeded()
            let archive = await self?.store?.archive
            let history = archive.flatMap { archive in
                archive.profiles.selectedUID.map { archive.pulls.history(of: $0) }
            } ?? PullHistory()
            guard !Task.isCancelled else { return }
            let (events, sink) = AsyncStream.makeStream(of: PullImportFlow.Event.self)
            let run = Task {
                let final = await importer.run(link: pastedLink, archive: history,
                                               onChange: { sink.yield(.importer($0, selected: nil)) },
                                               onProgress: { sink.yield(.progress($0)) })
                sink.yield(.importer(final, selected: nil))
                sink.finish()
            }
            await withTaskCancellationHandler {
                for await event in events {
                    guard !Task.isCancelled else { break }
                    self?.receiveImport(event)
                }
            } onCancel: {
                run.cancel()
            }
        }
    }

    private func receiveImport(_ event: PullImportFlow.Event) {
        guard case .importer(let state, _) = event else {
            pullImport = pullImport.on(event)
            return
        }
        pullImport = pullImport.on(.importer(state, selected: inputs.uid))
    }

    func stopImport() {
        pullImportTask?.cancel()
        pullImportTask = nil
        pullImport = pullImport.on(.youStop)
    }

    func closeImport() {
        pullImportTask?.cancel()
        pullImportTask = nil
        pullImport = pullImport.on(.youClose)
    }

    func addImportedPulls() async {
        guard !isSavingPullImport, case .preview(_, let summary) = pullImport else { return }
        let uid: GameUID
        let creatingProfile: Bool
        if let selected = inputs.uid {
            guard summary.uid == selected else { return }
            uid = selected
            creatingProfile = false
        } else {
            guard let importedUID = summary.uid else { return }
            uid = importedUID
            creatingProfile = true
        }
        let revision = accountRevision
        isSavingPullImport = true
        defer { isSavingPullImport = false }
        let records = summary.newRecords
        let standardPool = inputs.catalog.standardPool.itemIDs
        let now = services.now()
        let previousRegion = inputs.region
        let region = uid.region ?? previousRegion
        let saved = await write { (archive: inout PublicArchive) throws(PublicArchiveError) in
            if creatingProfile {
                let existing = archive.profiles[uid]
                let role = existing?.role ?? GameRole(uid: uid, region: region, nickname: "Proxy", level: 0)
                archive.profiles.upsert(role, linkedAccount: existing?.linkedAccount)
                try archive.profiles.select(uid)
                archive.absorbGuestScratchpad(into: uid)
            }
            _ = archive.pulls.merge(records, for: uid)
            archive.pulls.recordSync(for: uid, at: now)
            let history = archive.pulls.history(of: uid)
            archive.plans.update(for: uid) { $0.adoptImported(history, standardPool: standardPool, at: now) }
        }
        guard saved else { return }
        if inputs.uid == uid, creatingProfile || accountRevision == revision {
            pullSyncReceipt = PullSyncReceipt(uid: uid, count: records.count)
            pullImport = pullImport.on(.youAdd)
        } else {
            closeImport()
        }
        if creatingProfile { await reloadSelectedProfile() }
    }
}
