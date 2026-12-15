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
            let selected = archive?.profiles.selectedUID
            let history = selected.flatMap { archive?.pulls.history(of: $0) } ?? PullHistory()
            guard !Task.isCancelled else { return }
            let (events, sink) = AsyncStream.makeStream(of: PullImportFlow.Event.self)
            let run = Task {
                _ = await importer.run(link: pastedLink, archive: history, selectedUID: selected,
                                       onChange: { sink.yield(.importer($0, selected: nil)) },
                                       onProgress: { sink.yield(.progress($0)) })
                sink.finish()
            }
            await withTaskCancellationHandler {
                for await event in events {
                    guard !Task.isCancelled else { break }
                    await self?.receiveImport(event)
                }
            } onCancel: {
                run.cancel()
            }
        }
    }

    private func receiveImport(_ event: PullImportFlow.Event) async {
        guard case .importer(let state, _) = event else {
            pullImport = pullImport.on(event)
            return
        }
        let next = pullImport.on(.importer(state, selected: inputs.uid))
        if case .nothingNew(let link, let summary?) = next, let uid = summary.uid, inputs.uid == uid {
            let saved = await persistPullImport(summary, selected: uid, uid: uid)
            guard !Task.isCancelled, inputs.uid == uid, pullImport.isReading else { return }
            pullImport = saved == nil ? .checkSaveFailed(link: link) : next
        } else {
            pullImport = next
        }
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
        guard !isSavingPullImport, case .preview(let link, let summary) = pullImport, let uid = summary.uid else { return }
        let selected = inputs.uid
        guard selected == nil || selected == uid else {
            pullImport = .otherUID(link: link, uid: uid)
            return
        }
        isSavingPullImport = true
        defer { isSavingPullImport = false }
        guard let saved = await persistPullImport(summary, selected: selected, uid: uid) else {
            if let current = inputs.uid, current != uid { pullImport = .otherUID(link: link, uid: uid) }
            return
        }
        guard inputs.uid == uid else {
            closeImport()
            return
        }
        if saved.count > 0 {
            let receipt = PullSyncReceipt(uid: uid, count: saved.count)
            pullSyncReceipt = receipt
            pullImport = .added(link: link, receipt: receipt, channels: saved.channels)
        } else {
            pullImport = .nothingNew(link: link, summary: summary)
        }
        if selected == nil {
            Task { await reloadSelectedProfile() }
        }
    }

    private struct SavedImport: Sendable {
        let count: Int
        let channels: Int
    }

    private func persistPullImport(_ summary: SignalSearchImporter.Summary, selected: GameUID?,
                                   uid: GameUID) async -> SavedImport? {
        await openArchiveIfNeeded()
        guard let store, !Task.isCancelled, let region = uid.region, summary.uid == uid else { return nil }
        do {
            let saved = try await store.update { (archive: inout PublicArchive) throws(PublicArchiveError) -> SavedImport in
                guard archive.profiles.selectedUID == selected else { throw .pullAccountChanged }
                if selected == nil {
                    archive.profiles.upsert(GameRole(uid: uid, region: region, nickname: "Proxy", level: 0),
                                            linkedAccount: nil)
                }
                let history = archive.pulls.history(of: uid)
                let fresh = summary.newRecords.filter { !history.contains($0.id) }
                let count = archive.pulls.merge(fresh, for: uid)
                archive.pulls.recordImport(for: uid, at: summary.importedAt, pityEvidence: summary.pityEvidence)
                return SavedImport(count: count, channels: Set(fresh.map(\.channel)).count)
            }
            await adoptArchive(from: store)
            writeError = nil
            return saved
        } catch {
            await adoptArchive(from: store)
            StationLog.record(.store(.archiveSaveFailed))
            writeError = error
            return nil
        }
    }
}
