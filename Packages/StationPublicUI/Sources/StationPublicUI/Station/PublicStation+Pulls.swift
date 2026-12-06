import Foundation
import StationCore

extension PublicStation {
    func updatePlanner(_ change: @escaping @Sendable (inout PullPlanner, Date) -> Void) async {
        let uid = inputs.uid
        let now = services.now()
        await write { archive in archive.plans.update(for: uid) { change(&$0, now) } }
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

    func setWallet(_ wallet: PullWallet) async {
        await updatePlanner { planner, now in planner.setWallet(wallet, at: now) }
    }

    func addPolychromesToWallet(_ amount: Int) async {
        guard amount > 0 else { return }
        await updatePlanner { planner, now in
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

    /// Reads a pasted Signal Search link. The link stays in this task alone: it is never stored or logged.
    func importPulls(_ text: String) {
        guard !pullImport.isReading else { return }
        pullImportTask?.cancel()
        let archive = inputs.uid.map { inputs.archive.pulls.history(of: $0) } ?? PullHistory()
        let importer = SignalSearchImporter(session: services.session, now: services.now)
        pullImport = pullImport.on(.youPaste(PullImportFlow.Pasted(text)))
        pullImportTask = Task { [weak self] in
            let (events, sink) = AsyncStream.makeStream(of: PullImportFlow.Event.self)
            let run = Task {
                let final = await importer.run(link: text, archive: archive,
                                               onChange: { sink.yield(.importer($0, selected: nil)) },
                                               onProgress: { sink.yield(.progress($0)) })
                sink.yield(.importer(final, selected: nil))
                sink.finish()
            }
            await withTaskCancellationHandler {
                for await event in events { self?.receiveImport(event) }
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

    /// The read's new pulls join the archive and set each channel's pity and guarantee.
    func addImportedPulls() async {
        guard case .preview(_, let summary) = pullImport else { return }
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
        let records = summary.newRecords
        let standardPool = inputs.catalog.standardPool.itemIDs
        let now = services.now()
        let previousRegion = inputs.region
        let region = uid.region ?? previousRegion
        await write { (archive: inout PublicArchive) throws(PublicArchiveError) in
            if creatingProfile {
                let existing = archive.profiles[uid]
                let role = existing?.role ?? GameRole(uid: uid, region: region, nickname: "Proxy", level: 0)
                archive.profiles.upsert(role, linkedAccount: existing?.linkedAccount)
                try archive.profiles.select(uid)
                archive.absorbGuestScratchpad(into: uid)
            }
            _ = archive.pulls.merge(records, for: uid)
            let history = archive.pulls.history(of: uid)
            archive.plans.update(for: uid) { $0.adoptImported(history, standardPool: standardPool, at: now) }
        }
        if creatingProfile {
            resolveAccount(inputs.archive.profiles.selected)
            if inputs.region != previousRegion {
                await refresh()
            }
        }
        pullImport = pullImport.on(.youAdd)
    }
}
