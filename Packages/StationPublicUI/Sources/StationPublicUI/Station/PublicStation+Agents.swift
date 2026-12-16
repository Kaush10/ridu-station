import Foundation
import StationCore

nonisolated public struct AgentReads: Equatable, Sendable {
    public var isReading = false
    public var readingAgents: Set<AgentID> = []
    public var showcaseTriedAt: Date?
    public var showcaseError: EnkaError?
    public var buildsError: HoYoLABError?
    public var agentBuildErrors: [AgentID: HoYoLABError] = [:]
    /// M12: failures in a row of the roster read and of each agent's Build read.
    public var rosterFailures = FailureStreak()
    public var buildFailures: [AgentID: FailureStreak] = [:]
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
        guard !Task.isCancelled, let role = inputs.account.role, !inputs.agentReads.isReading else { return }
        let now = services.now()
        guard showcaseDue(at: now, force: force) || buildsDue(at: now, force: force) else { return }
        let revision = accountRevision
        inputs.agentReads.isReading = true
        defer { if accountRevision == revision { inputs.agentReads.isReading = false } }
        async let showcase: Void = readShowcase(role, force: force, revision: revision)
        async let builds: Void = readBuilds(role, force: force, revision: revision)
        _ = await (showcase, builds)
    }

    /// A manual retry can resume a transient failure. Account actions still need sign-in or verification.
    func retryBuilds(of agent: AgentID? = nil) async {
        if case .retryLater = inputs.gate { setGate(inputs.gate.on(.youRetried)) }
        if let agent {
            await readBuild(of: agent, force: true)
        } else {
            await readAgents(force: true)
        }
    }

    /// Reads a single owned agent's build on demand when it is missing or stale, or now when `force`d.
    public func readBuild(of agent: AgentID, force: Bool = false) async {
        guard !Task.isCancelled, let role = inputs.account.role, let account = inputs.account.hoYoLABID,
              let client else { return }
        let now = services.now()
        guard inputs.gate.allowsBackgroundRead(at: now) else { return }
        let roster = inputs.archive.roster[role.uid]
        let owned = roster.agents?.value.contains { $0.id == agent }
            ?? roster.showcase?.agents.contains(agent)
            ?? false
        guard owned else { return }
        if !force, let existing = roster.build(of: agent), now.isWithin(Self.buildsReadAfter, of: existing.readAt) {
            return
        }
        guard !inputs.agentReads.readingAgents.contains(agent) else { return }
        let revision = accountRevision
        inputs.agentReads.readingAgents.insert(agent)
        defer {
            if accountRevision == revision {
                inputs.agentReads.readingAgents.remove(agent)
            }
        }
        do throws(HoYoLABError) {
            let build = try await client.agentBuild(agent, for: role)
            guard !Task.isCancelled, revision == accountRevision else { return }
            await write { [catalog = inputs.catalog, clock = services.now] archive in
                guard archive.profiles[role.uid]?.linkedAccount == account else { return }
                archive.recordBuilds([build], for: role.uid, readAt: now, now: clock(), catalog: catalog)
            }
            guard revision == accountRevision else { return }
            inputs.agentReads.agentBuildErrors[agent] = nil
            inputs.agentReads.buildFailures[agent, default: FailureStreak()].record(success: true)
        } catch {
            guard !Task.isCancelled, error != .cancelled, revision == accountRevision else { return }
            inputs.agentReads.agentBuildErrors[agent] = error
            inputs.agentReads.buildFailures[agent, default: FailureStreak()].record(success: false)
            if error.isGlobalFailure {
                setGate(inputs.gate.on(.readFailed(error, at: services.now())))
            }
        }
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

    private func showcaseDue(at now: Date, force: Bool) -> Bool {
        if let showcase = inputs.roster?.showcase, showcase.readAt <= now, now < showcase.refreshesAt { return false }
        if !force, let tried = inputs.agentReads.showcaseTriedAt, inputs.agentReads.showcaseError != nil,
           now.isWithin(Self.showcaseRetryAfter, of: tried) { return false }
        return true
    }

    private func buildsDue(at now: Date, force: Bool) -> Bool {
        guard inputs.account.hoYoLABID != nil, client != nil, inputs.gate.allowsBackgroundRead(at: now) else { return false }
        guard !force, let readAt = inputs.roster?.buildsReadAt else { return true }
        return !now.isWithin(Self.buildsReadAfter, of: readAt)
    }

    func readShowcase(_ role: GameRole, force: Bool, revision: UUID) async {
        let now = services.now()
        guard !Task.isCancelled, revision == accountRevision, showcaseDue(at: now, force: force) else { return }
        inputs.agentReads.showcaseTriedAt = now
        let tables = await enkaTables.tables
        guard !Task.isCancelled, revision == accountRevision else { return }
        let client = EnkaZZZClient(session: services.session, tables: tables, now: services.now)
        do throws(EnkaError) {
            let showcase = try await client.showcase(uid: role.uid)
            guard !Task.isCancelled, revision == accountRevision else { return }
            inputs.agentReads.showcaseError = nil
            await write { [catalog = inputs.catalog, clock = services.now] in
                $0.recordShowcase(showcase, for: role.uid, readAt: now, now: clock(), catalog: catalog)
            }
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
        guard buildsDue(at: now, force: force) else { return }
        let agents: [HoYoLABAgentSummary]
        if let known = roster.agents?.value {
            agents = known
        } else {
            do throws(HoYoLABError) {
                agents = try await client.agents(for: role)
            } catch {
                guard !Task.isCancelled, error != .cancelled, revision == accountRevision else { return }
                inputs.agentReads.buildsError = error
                inputs.agentReads.rosterFailures.record(success: false)
                if error.isGlobalFailure {
                    setGate(inputs.gate.on(.readFailed(error, at: services.now())))
                }
                return
            }
            guard !Task.isCancelled, revision == accountRevision else { return }
            await write { [clock = services.now] archive in
                guard archive.profiles[role.uid]?.linkedAccount == account else { return }
                archive.roster.recordAgents(agents, for: role.uid, readAt: now, now: clock())
            }
        }
        guard !Task.isCancelled, revision == accountRevision else { return }
        let result = await client.readAgentBuilds(agents.map(\.id), for: role) { [weak self] batch in
            guard let self else { return }
            await self.recordFetchedBuilds(batch, for: role.uid, account: account, readAt: now, revision: revision)
        }
        guard revision == accountRevision else { return }
        if let error = result.error {
            guard !Task.isCancelled, error != .cancelled else { return }
            inputs.agentReads.buildsError = error
            inputs.agentReads.rosterFailures.record(success: false)
            if error.isGlobalFailure {
                setGate(inputs.gate.on(.readFailed(error, at: services.now())))
            }
            return
        }
        guard !Task.isCancelled else { return }
        await write { [clock = services.now] archive in
            guard archive.profiles[role.uid]?.linkedAccount == account else { return }
            archive.recordHoYoLABBuildsRead(for: role.uid, at: now, now: clock())
        }
        guard revision == accountRevision else { return }
        inputs.agentReads.buildsError = nil
        inputs.agentReads.rosterFailures.record(success: true)
    }

    private func recordFetchedBuilds(_ builds: [AgentBuild], for uid: GameUID, account: HoYoLABAccountID,
                                     readAt: Date, revision: UUID) async {
        guard revision == accountRevision, !builds.isEmpty else { return }
        for build in builds {
            inputs.agentReads.agentBuildErrors[build.agentID] = nil
            inputs.agentReads.buildFailures[build.agentID]?.record(success: true)
        }
        await write { [catalog = inputs.catalog, clock = services.now] archive in
            guard archive.profiles[uid]?.linkedAccount == account else { return }
            archive.recordBuilds(builds, for: uid, readAt: readAt, now: clock(), catalog: catalog)
        }
    }
}
