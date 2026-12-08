import Foundation
import StationCore

nonisolated public struct AgentReads: Equatable, Sendable {
    public var isReading = false
    public var showcaseTriedAt: Date?
    public var showcaseError: EnkaError?
    public var buildsError: HoYoLABError?
}

extension PublicInputs {
    public var roster: AgentRoster? { uid.map { archive.roster[$0] } }
}

extension PublicStation {
    static let buildsReadAfter: TimeInterval = 30 * 60
    static let showcaseRetryAfter: TimeInterval = 5 * 60

    /// Reads the Enka showcase once its refresh time passes, and HoYoLAB builds once the last read is
    /// `buildsReadAfter` old, or now when `force`d. The archive grades and snapshots what changed.
    public func readAgents(force: Bool = false) async {
        guard let role = inputs.account.role, !inputs.agentReads.isReading else { return }
        let revision = accountRevision
        inputs.agentReads.isReading = true
        defer { if accountRevision == revision { inputs.agentReads.isReading = false } }
        async let showcase: Void = readShowcase(role, force: force, revision: revision)
        async let builds: Void = readBuilds(role, force: force, revision: revision)
        _ = await (showcase, builds)
    }

    public func setStarred(_ starred: Bool, agent: AgentID) async {
        guard let uid = inputs.uid else { return }
        await write { $0.roster.setStarred(starred, agent: agent, for: uid) }
    }

    public func pinBaseline(_ snapshot: BuildSnapshot) async {
        guard let uid = inputs.uid else { return }
        await write { (archive: inout PublicArchive) throws(PublicArchiveError) in
            try archive.builds.pinBaseline(snapshot, for: uid)
        }
    }

    public func unpinBaseline(of agent: AgentID) async {
        guard let uid = inputs.uid else { return }
        await write { $0.builds.unpinBaseline(of: agent, for: uid) }
    }

    func readShowcase(_ role: GameRole, force: Bool, revision: UUID) async {
        guard !Task.isCancelled, revision == accountRevision else { return }
        let now = services.now()
        if let showcase = inputs.roster?.showcase, now < showcase.refreshesAt { return }
        if !force, let tried = inputs.agentReads.showcaseTriedAt, inputs.agentReads.showcaseError != nil,
           now.timeIntervalSince(tried) < Self.showcaseRetryAfter { return }
        inputs.agentReads.showcaseTriedAt = now
        let tables = await enkaTables.tables
        guard !Task.isCancelled, revision == accountRevision else { return }
        let client = EnkaZZZClient(session: services.session, tables: tables, now: services.now)
        do throws(EnkaError) {
            let showcase = try await client.showcase(uid: role.uid)
            guard !Task.isCancelled, revision == accountRevision else { return }
            inputs.agentReads.showcaseError = nil
            await write { [catalog = inputs.catalog] in $0.recordShowcase(showcase, for: role.uid, readAt: now, catalog: catalog) }
        } catch {
            guard !Task.isCancelled, revision == accountRevision else { return }
            inputs.agentReads.showcaseError = error
        }
    }

    private func readBuilds(_ role: GameRole, force: Bool, revision: UUID) async {
        guard !Task.isCancelled, revision == accountRevision, let account = inputs.account.hoYoLABID,
              let client else { return }
        let now = services.now()
        let roster = inputs.archive.roster[role.uid]
        guard inputs.gate.allowsBackgroundRead(at: now) else { return }
        if !force, let readAt = roster.buildsReadAt, now.timeIntervalSince(readAt) < Self.buildsReadAfter { return }
        do throws(HoYoLABError) {
            let agents: [HoYoLABAgentSummary]
            if let known = roster.agents?.value {
                agents = known
            } else {
                agents = try await client.agents(for: role)
                guard !Task.isCancelled, revision == accountRevision else { return }
                await write { archive in
                    guard archive.profiles[role.uid]?.linkedAccount == account else { return }
                    archive.roster.recordAgents(agents, for: role.uid, readAt: now)
                }
            }
            guard !Task.isCancelled, revision == accountRevision else { return }
            let builds = try await client.agentBuilds(agents.map(\.id), for: role)
            guard !Task.isCancelled, revision == accountRevision else { return }
            await write { [catalog = inputs.catalog] archive in
                guard archive.profiles[role.uid]?.linkedAccount == account else { return }
                archive.recordBuilds(builds, for: role.uid, readAt: now, catalog: catalog)
                archive.recordHoYoLABBuildsRead(for: role.uid, at: now)
            }
            guard revision == accountRevision else { return }
            inputs.agentReads.buildsError = nil
        } catch {
            guard !Task.isCancelled, error != .cancelled, revision == accountRevision else { return }
            inputs.agentReads.buildsError = error
            if error.isGlobalFailure {
                setGate(inputs.gate.on(.readFailed(error, at: services.now())))
            }
        }
    }
}
