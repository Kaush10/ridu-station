import Foundation
import StationCore

nonisolated public enum CodexKey {
    public static func normalize(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                     locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: #"[‐‑‒–—−]"#, with: "-", options: .regularExpression)
            .replacingOccurrences(of: "_", with: " ")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}

nonisolated public struct PublicCompanionState: Equatable, Sendable {
    public var currentAssaultBrief: DeadlyAssaultCycleBrief?
    public var recentAssaultBriefs: [DeadlyAssaultCycleBrief] = []
    public var bossesByKey: [String: BossIntel] = [:]
    public var wEnginesByID: [Int: WEngineCodexEntry] = [:]
    public var wEnginesByKey: [String: WEngineCodexEntry] = [:]
    public var driveDiscsByID: [Int: DriveDiscCodexEntry] = [:]
    public var driveDiscsByKey: [String: DriveDiscCodexEntry] = [:]
    public var isLoadingCycle = false
    public var loadingBossKeys: Set<String> = []
    public var loadingWEngineKeys: Set<String> = []
    public var loadingDriveDiscKeys: Set<String> = []
    public var isOffline = false

    public init() {}

    public func bossIntel(named name: String) -> BossIntel? {
        let key = CodexKey.normalize(name)
        if let exact = bossesByKey[key] { return exact }
        return bossesByKey.values.first {
            CodexKey.normalize($0.name) == key || CodexKey.normalize($0.wikiTitle) == key
        }
    }

    public func stageBrief(for bossName: String, cycleId: String? = nil) -> (cycle: DeadlyAssaultCycleBrief, stage: DeadlyAssaultStageBrief)? {
        let key = CodexKey.normalize(bossName)
        let pool: [DeadlyAssaultCycleBrief] = if let cycleId {
            ([currentAssaultBrief].compactMap { $0 } + recentAssaultBriefs).filter { $0.cycleId == cycleId }
        } else {
            [currentAssaultBrief].compactMap { $0 } + recentAssaultBriefs
        }
        for cycle in pool {
            if let stage = cycle.stages.first(where: { CodexKey.normalize($0.bossName) == key }) {
                return (cycle, stage)
            }
        }
        return nil
    }

    public func assaultBrief(cycleId: String?) -> DeadlyAssaultCycleBrief? {
        guard let cycleId else { return currentAssaultBrief ?? recentAssaultBriefs.first }
        if currentAssaultBrief?.cycleId == cycleId { return currentAssaultBrief }
        return recentAssaultBriefs.first { $0.cycleId == cycleId } ?? currentAssaultBrief
    }

    public func wEngine(id: Int?, name: String) -> WEngineCodexEntry? {
        if let id, let entry = wEnginesByID[id] { return entry }
        return wEnginesByKey[CodexKey.normalize(name)]
    }

    public func driveDisc(id: Int?, name: String) -> DriveDiscCodexEntry? {
        if let id, let entry = driveDiscsByID[id] { return entry }
        return driveDiscsByKey[CodexKey.normalize(name)]
    }
}

extension PublicStation {
    public func loadAssaultBriefs() async {
        if let task = assaultBriefsTask {
            await task.value
            return
        }
        guard !Task.isCancelled else { return }
        let revision = regionRevision
        let region = inputs.region
        inputs.companion.isLoadingCycle = true
        let task = Task { [weak self] in
            guard let self else { return }
            await readAssaultBriefs(for: region, revision: revision)
            if regionRevision == revision {
                assaultBriefsTask = nil
                inputs.companion.isLoadingCycle = false
            }
        }
        assaultBriefsTask = task
        await task.value
    }

    private func readAssaultBriefs(for region: ServerRegion, revision: UUID) async {
        let client = DeadlyAssaultCycleClient(session: services.session, apiURL: services.wikiAPIURL,
                                              cacheDirectory: services.companionCacheDirectory, now: services.now)
        let now = services.now()
        do {
            let recent = try await client.recentCycles(limit: 4, on: region)
            guard !Task.isCancelled, regionRevision == revision, inputs.region == region else { return }
            let current = recent.first { $0.startsAt <= now && now < $0.endsAt } ?? recent.first
            inputs.companion.recentAssaultBriefs = recent
            inputs.companion.currentAssaultBrief = current
            if let current {
                for stage in current.stages {
                    guard !Task.isCancelled, regionRevision == revision, inputs.region == region else { return }
                    await loadBossIntel(named: stage.bossName)
                }
            }
        } catch {
            guard !Task.isCancelled, regionRevision == revision, inputs.region == region else { return }
            if Self.isNetworkOffline(error) {
                inputs.companion.isOffline = true
            }
        }
    }

    public func loadBossIntel(named name: String) async {
        let key = CodexKey.normalize(name)
        guard !key.isEmpty, !inputs.companion.loadingBossKeys.contains(key) else { return }
        inputs.companion.loadingBossKeys.insert(key)
        defer { inputs.companion.loadingBossKeys.remove(key) }
        let client = BossIntelClient(session: services.session, apiURL: services.wikiAPIURL,
                                     cacheDirectory: services.companionCacheDirectory, now: services.now)
        do {
            let intel = try await client.boss(named: name)
            inputs.companion.bossesByKey[key] = intel
            inputs.companion.bossesByKey[CodexKey.normalize(intel.name)] = intel
            inputs.companion.bossesByKey[CodexKey.normalize(intel.wikiTitle)] = intel
        } catch {
            if Self.isNetworkOffline(error) {
                inputs.companion.isOffline = true
            }
        }
    }

    public func loadWEngine(id: Int?, name: String) async {
        let key = id.map { "id:\($0)" } ?? "name:\(CodexKey.normalize(name))"
        guard !inputs.companion.loadingWEngineKeys.contains(key) else { return }
        inputs.companion.loadingWEngineKeys.insert(key)
        defer { inputs.companion.loadingWEngineKeys.remove(key) }
        let client = GearCodexClient(cacheDirectory: services.companionCacheDirectory, session: services.session,
                                     apiURL: services.wikiAPIURL, catalog: inputs.catalog, now: services.now)
        do {
            let entry: WEngineCodexEntry? = if let id {
                try await client.wEngine(id: id)
            } else {
                try await client.wEngine(named: name)
            }
            if let entry {
                inputs.companion.wEnginesByID[entry.id] = entry
                inputs.companion.wEnginesByKey[CodexKey.normalize(entry.name)] = entry
            }
        } catch {
            if Self.isNetworkOffline(error) {
                inputs.companion.isOffline = true
            }
        }
    }

    public func loadDriveDisc(id: Int?, name: String) async {
        let key = id.map { "id:\($0)" } ?? "name:\(CodexKey.normalize(name))"
        guard !inputs.companion.loadingDriveDiscKeys.contains(key) else { return }
        inputs.companion.loadingDriveDiscKeys.insert(key)
        defer { inputs.companion.loadingDriveDiscKeys.remove(key) }
        let client = GearCodexClient(cacheDirectory: services.companionCacheDirectory, session: services.session,
                                     apiURL: services.wikiAPIURL, catalog: inputs.catalog, now: services.now)
        do {
            let entry: DriveDiscCodexEntry? = if let id {
                try await client.driveDiscSet(id: id)
            } else {
                try await client.driveDiscSet(named: name)
            }
            if let entry {
                inputs.companion.driveDiscsByID[entry.id] = entry
                inputs.companion.driveDiscsByKey[CodexKey.normalize(entry.name)] = entry
            }
        } catch {
            if Self.isNetworkOffline(error) {
                inputs.companion.isOffline = true
            }
        }
    }

    private static func isNetworkOffline(_ error: any Error) -> Bool {
        if let urlError = error as? URLError {
            return [.notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost,
                    .cannotFindHost, .dataNotAllowed, .internationalRoamingOff].contains(urlError.code)
        }
        return false
    }
}
