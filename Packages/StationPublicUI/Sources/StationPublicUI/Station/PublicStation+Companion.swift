import Foundation
import StationCore
import StationDesignKit
import Synchronization

struct CompanionDetailLoadKey: Hashable {
    let loading: WritableKeyPath<PublicCompanionState, Set<String>>
    let lookup: String
}

nonisolated public enum CodexKey {
    private static let posixLocale = Locale(identifier: "en_US_POSIX")

    public static func normalize(_ name: String) -> String {
        var allASCII = true
        for byte in name.utf8 where byte >= 0x80 {
            allASCII = false
            break
        }
        if allASCII {
            var out: [UInt8] = []
            out.reserveCapacity(name.utf8.count)
            var pendingSpace = false
            for raw in name.utf8 {
                if raw == 0x5F || raw == 0x20 || raw == 0x09 || raw == 0x0A || raw == 0x0D || raw == 0x0B || raw == 0x0C {
                    if !out.isEmpty { pendingSpace = true }
                } else {
                    if pendingSpace {
                        out.append(0x20)
                        pendingSpace = false
                    }
                    let lower = (raw >= 0x41 && raw <= 0x5A) ? (raw &+ 32) : raw
                    out.append(lower)
                }
            }
            return String(decoding: out, as: UTF8.self)
        }

        let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                                  locale: posixLocale)
        var result = ""
        result.reserveCapacity(folded.utf8.count)
        var pendingSpace = false
        for scalar in folded.unicodeScalars {
            switch scalar.value {
            case 0x2010, 0x2011, 0x2012, 0x2013, 0x2014, 0x2212: // ‐ ‑ ‒ – — −
                if pendingSpace {
                    result.append(" ")
                    pendingSpace = false
                }
                result.append("-")
            case 0x5F: // '_'
                if !result.isEmpty { pendingSpace = true }
            default:
                if Character(scalar).isWhitespace {
                    if !result.isEmpty { pendingSpace = true }
                } else {
                    if pendingSpace {
                        result.append(" ")
                        pendingSpace = false
                    }
                    result.unicodeScalars.append(scalar)
                }
            }
        }
        return result
    }
}

nonisolated public enum RiduStrollRole: String, Hashable, CaseIterable, Sendable {
    case codesWaiting
    case codesAlreadyUsed
    case codesAfterglow
    case endgameAfterglow
    case endgameTrophyCorner

    public var stickerID: String {
        switch self {
        case .codesWaiting: "3306"
        case .codesAlreadyUsed: "8891"
        case .codesAfterglow: "4983"
        case .endgameAfterglow: "5071"
        case .endgameTrophyCorner: "5072"
        }
    }

    public var packID: String {
        switch self {
        case .codesWaiting: "794"
        case .codesAfterglow: "982"
        case .codesAlreadyUsed: "1965"
        case .endgameAfterglow, .endgameTrophyCorner: "1035"
        }
    }
}

nonisolated public enum RiduStrollSlot: String, Hashable, CaseIterable, Sendable {
    case celebration
    case trophyCorner
}

nonisolated public struct PublicCompanionState: Equatable, Sendable {
    public static let maxBossEntries = 48
    public static let maxGearEntries = 64
    public static let maxEventArtworkEntries = 64

    private static let revisionCounter = Mutex<UInt64>(0)

    private static func nextRevision() -> UInt64 {
        revisionCounter.withLock { counter in
            counter &+= 1
            return counter
        }
    }

    public var currentAssaultBrief: DeadlyAssaultCycleBrief? {
        didSet { assaultRevision = Self.nextRevision() }
    }
    public var recentAssaultBriefs: [DeadlyAssaultCycleBrief] = [] {
        didSet { assaultRevision = Self.nextRevision() }
    }
    public var bossesByKey: [String: BossIntel] = [:] {
        didSet { bossesRevision = Self.nextRevision() }
    }
    public var wEnginesByID: [Int: WEngineCodexEntry] = [:] {
        didSet { wEnginesRevision = Self.nextRevision() }
    }
    public var wEnginesByKey: [String: WEngineCodexEntry] = [:] {
        didSet { wEnginesRevision = Self.nextRevision() }
    }
    public var driveDiscsByID: [Int: DriveDiscCodexEntry] = [:] {
        didSet { driveDiscsRevision = Self.nextRevision() }
    }
    public var driveDiscsByKey: [String: DriveDiscCodexEntry] = [:] {
        didSet { driveDiscsRevision = Self.nextRevision() }
    }
    public var riduStroll: RiduStrollCatalog?
    public var eventArtworkByID: [String: [URL]] = [:]
    public var isLoadingCycle = false
    public var isLoadingRiduStroll = false
    public var loadingBossKeys: Set<String> = []
    public var loadingWEngineKeys: Set<String> = []
    public var loadingDriveDiscKeys: Set<String> = []
    public var loadingEventArtworkIDs: Set<String> = []
    public var isOffline = false

    private(set) var assaultRevision: UInt64
    private(set) var bossesRevision: UInt64
    private(set) var wEnginesRevision: UInt64
    private(set) var driveDiscsRevision: UInt64

    private var bossOrder: [String] = []
    private var bossAliases: [String: Set<String>] = [:]
    private var wEngineOrder: [Int] = []
    private var driveDiscOrder: [Int] = []
    private var eventArtworkOrder: [String] = []

    public init() {
        assaultRevision = Self.nextRevision()
        bossesRevision = Self.nextRevision()
        wEnginesRevision = Self.nextRevision()
        driveDiscsRevision = Self.nextRevision()
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.currentAssaultBrief == rhs.currentAssaultBrief
            && lhs.recentAssaultBriefs == rhs.recentAssaultBriefs
            && lhs.bossesByKey == rhs.bossesByKey
            && lhs.wEnginesByID == rhs.wEnginesByID
            && lhs.wEnginesByKey == rhs.wEnginesByKey
            && lhs.driveDiscsByID == rhs.driveDiscsByID
            && lhs.driveDiscsByKey == rhs.driveDiscsByKey
            && lhs.riduStroll == rhs.riduStroll
            && lhs.eventArtworkByID == rhs.eventArtworkByID
            && lhs.isLoadingCycle == rhs.isLoadingCycle
            && lhs.isLoadingRiduStroll == rhs.isLoadingRiduStroll
            && lhs.loadingBossKeys == rhs.loadingBossKeys
            && lhs.loadingWEngineKeys == rhs.loadingWEngineKeys
            && lhs.loadingDriveDiscKeys == rhs.loadingDriveDiscKeys
            && lhs.loadingEventArtworkIDs == rhs.loadingEventArtworkIDs
            && lhs.isOffline == rhs.isOffline
            && lhs.bossOrder == rhs.bossOrder
            && lhs.bossAliases == rhs.bossAliases
            && lhs.wEngineOrder == rhs.wEngineOrder
            && lhs.driveDiscOrder == rhs.driveDiscOrder
            && lhs.eventArtworkOrder == rhs.eventArtworkOrder
    }

    public mutating func store(boss intel: BossIntel, lookupKey: String? = nil, maxEntries: Int = Self.maxBossEntries) {
        let cap = max(1, maxEntries)
        let canonical = CodexKey.normalize(intel.wikiTitle)
        var keys: Set<String> = [canonical, CodexKey.normalize(intel.name)]
        if let lookupKey, !lookupKey.isEmpty { keys.insert(lookupKey) }
        for key in keys {
            bossesByKey[key] = intel
        }
        bossAliases[canonical, default: []].formUnion(keys)
        if let index = bossOrder.firstIndex(of: canonical) {
            bossOrder.remove(at: index)
        }
        bossOrder.append(canonical)
        while bossOrder.count > cap {
            let evicted = bossOrder.removeFirst()
            let aliases = bossAliases.removeValue(forKey: evicted) ?? [evicted]
            let retainedAliases = Set(bossAliases.values.flatMap { $0 })
            for alias in aliases where !retainedAliases.contains(alias) {
                bossesByKey.removeValue(forKey: alias)
            }
        }
    }

    public mutating func store(wEngine entry: WEngineCodexEntry, maxEntries: Int = Self.maxGearEntries) {
        let cap = max(1, maxEntries)
        let normalizedName = CodexKey.normalize(entry.name)
        wEnginesByID[entry.id] = entry
        wEnginesByKey[normalizedName] = entry
        if let index = wEngineOrder.firstIndex(of: entry.id) {
            wEngineOrder.remove(at: index)
        }
        wEngineOrder.append(entry.id)
        while wEngineOrder.count > cap {
            let evictedID = wEngineOrder.removeFirst()
            if let evicted = wEnginesByID.removeValue(forKey: evictedID) {
                let evictedKey = CodexKey.normalize(evicted.name)
                if wEnginesByKey[evictedKey]?.id == evictedID {
                    wEnginesByKey.removeValue(forKey: evictedKey)
                }
            }
        }
    }

    public mutating func store(driveDisc entry: DriveDiscCodexEntry, maxEntries: Int = Self.maxGearEntries) {
        let cap = max(1, maxEntries)
        let normalizedName = CodexKey.normalize(entry.name)
        driveDiscsByID[entry.id] = entry
        driveDiscsByKey[normalizedName] = entry
        if let index = driveDiscOrder.firstIndex(of: entry.id) {
            driveDiscOrder.remove(at: index)
        }
        driveDiscOrder.append(entry.id)
        while driveDiscOrder.count > cap {
            let evictedID = driveDiscOrder.removeFirst()
            if let evicted = driveDiscsByID.removeValue(forKey: evictedID) {
                let evictedKey = CodexKey.normalize(evicted.name)
                if driveDiscsByKey[evictedKey]?.id == evictedID {
                    driveDiscsByKey.removeValue(forKey: evictedKey)
                }
            }
        }
    }

    public func bossIntel(named name: String) -> BossIntel? {
        bossesByKey[CodexKey.normalize(name)]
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

    public mutating func store(eventArtwork urls: [URL], for eventID: String,
                               maxEntries: Int = Self.maxEventArtworkEntries) {
        let cap = max(1, maxEntries)
        eventArtworkByID[eventID] = urls
        if let index = eventArtworkOrder.firstIndex(of: eventID) {
            eventArtworkOrder.remove(at: index)
        }
        eventArtworkOrder.append(eventID)
        while eventArtworkOrder.count > cap {
            let evicted = eventArtworkOrder.removeFirst()
            eventArtworkByID.removeValue(forKey: evicted)
        }
    }

    public func sticker(for role: RiduStrollRole) -> RiduStrollSticker? {
        riduStroll?.sticker(id: role.stickerID)
    }

    public func stickerURL(for role: RiduStrollRole) -> URL? {
        sticker(for: role)?.imageURL
    }

    public static let endgameStickerAssociations: [AgentID: [RiduStrollSlot: String]] = [
        AgentID(1261): [.celebration: "5071", .trophyCorner: "5072"],
        AgentID(1171): [.celebration: "7486", .trophyCorner: "7492"],
        AgentID(1251): [.celebration: "5075", .trophyCorner: "5073"],
        AgentID(1241): [.celebration: "5077", .trophyCorner: "5076"],
        AgentID(1271): [.celebration: "5078", .trophyCorner: "5074"],
        AgentID(1281): [.celebration: "7488", .trophyCorner: "7488"],
        AgentID(1151): [.celebration: "7490", .trophyCorner: "7490"],
        AgentID(1391): [.celebration: "8885", .trophyCorner: "8885"],
        AgentID(1371): [.celebration: "8896", .trophyCorner: "8893"],
    ]

    public func sticker(for agents: [AgentID], slot: RiduStrollSlot) -> RiduStrollSticker? {
        guard let catalog = riduStroll else { return nil }
        for agentID in agents {
            if let stickerID = Self.endgameStickerAssociations[agentID]?[slot],
               let found = catalog.sticker(id: stickerID) {
                return found
            }
        }
        return nil
    }

    public func stickerURL(for agents: [AgentID], slot: RiduStrollSlot) -> URL? {
        sticker(for: agents, slot: slot)?.imageURL
    }

    public func eventArtworkCandidates(for event: PublicEventRow, officialCovers: [URL] = [],
                                       fallback: URL? = nil) -> [URL] {
        let resolvedStatic = (eventArtworkByID[event.id] ?? []).filter(EventArtwork.isStatic)
        return EventArtwork.candidates(feedCover: event.cover, staticCovers: officialCovers + resolvedStatic,
                                       fallback: fallback)
    }

    public func staticEventCover(for event: PublicEventRow, officialCovers: [URL] = [],
                                 fallback: URL? = nil) -> URL? {
        eventArtworkCandidates(for: event, officialCovers: officialCovers, fallback: fallback)
            .first(where: EventArtwork.isStatic)
    }
}

nonisolated enum CompanionDetail<Value: Hashable & Sendable>: Hashable, Sendable {
    case loading
    case ready(Value, cachedAt: Date?)
    case unavailable(offline: Bool)
}

private final class StationCompanionClients {
    let assaultCycles: DeadlyAssaultCycleClient
    let shiyuCycles: ShiyuCycleClient
    let bossIntel: BossIntelClient
    let riduStroll: RiduStrollClient
    var riduStrollReaders = 0
    let eventArtwork: EventArtworkClient
    let interKnotMedia: InterKnotMediaClient
    private let services: PublicServices
    private var gearCodexEntry: (catalog: PublicCatalog, client: GearCodexClient)?
    private var agentKitEntry: (catalog: PublicCatalog, client: AgentKitClient)?

    init(services: PublicServices) {
        self.services = services
        assaultCycles = DeadlyAssaultCycleClient(session: services.session, apiURL: services.wikiAPIURL,
                                                 cacheDirectory: services.companionCacheDirectory, now: services.now)
        shiyuCycles = ShiyuCycleClient(session: services.session, apiURL: services.wikiAPIURL,
                                      cacheDirectory: services.companionCacheDirectory, now: services.now)
        bossIntel = BossIntelClient(session: services.session, apiURL: services.wikiAPIURL,
                                    cacheDirectory: services.companionCacheDirectory, now: services.now)
        riduStroll = RiduStrollClient(cacheDirectory: services.companionCacheDirectory, session: services.session,
                                      now: services.now)
        eventArtwork = EventArtworkClient(cacheDirectory: services.companionCacheDirectory, session: services.session,
                                          apiURL: services.wikiAPIURL, now: services.now)
        interKnotMedia = InterKnotMediaClient(cacheDirectory: services.companionCacheDirectory, session: services.session,
                                              apiURL: services.wikiAPIURL, now: services.now)
    }

    func gearCodex(for catalog: PublicCatalog, tables: EnkaTables) -> GearCodexClient {
        if let existing = gearCodexEntry, existing.catalog == catalog {
            return existing.client
        }
        let client = GearCodexClient(cacheDirectory: services.companionCacheDirectory, session: services.session,
                                     apiURL: services.wikiAPIURL, catalog: catalog, tables: tables, now: services.now)
        gearCodexEntry = (catalog, client)
        return client
    }

    func agentKit(for catalog: PublicCatalog) -> AgentKitClient {
        if let existing = agentKitEntry, existing.catalog == catalog {
            return existing.client
        }
        let client = AgentKitClient(session: services.session, apiURL: services.wikiAPIURL,
                                    cacheDirectory: services.companionCacheDirectory, catalog: catalog, now: services.now)
        agentKitEntry = (catalog, client)
        return client
    }
}

private let stationCompanionClients = NSMapTable<PublicStation, StationCompanionClients>.weakToStrongObjects()

extension PublicStation {
    private var companionClients: StationCompanionClients {
        if let existing = stationCompanionClients.object(forKey: self) {
            return existing
        }
        let created = StationCompanionClients(services: services)
        stationCompanionClients.setObject(created, forKey: self)
        return created
    }

    var interKnotMedia: InterKnotMediaClient { companionClients.interKnotMedia }

    /// The day's Inter-Knot ticket, streamed from the wiki and cached on disk. Nil offline or without remote art.
    func interKnotTicketArt(on day: GameDay) async -> TodayPassArt? {
        guard inputs.remoteArt else { return nil }
        return await Self.loadTicketArt(interKnotMedia, on: day)
    }

    func canStillLoadInterKnotTicketArt(on day: GameDay) async -> Bool {
        guard inputs.remoteArt else { return false }
        return await interKnotMedia.canStillLoad(on: day)
    }

    /// Saves the next day's ticket once `day`'s is up, so the reset swaps straight to it.
    func prepareInterKnotTicketArt(after day: GameDay) async {
        guard inputs.remoteArt else { return }
        await interKnotMedia.prepare(after: day)
    }

    @concurrent nonisolated private static func loadTicketArt(_ client: InterKnotMediaClient,
                                                              on day: GameDay) async -> TodayPassArt? {
        await client.cutout(on: day).flatMap(TodayPassArt.init)
    }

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
        let client = companionClients.assaultCycles
        let startedAt = services.now()
        do {
            let recent = try await client.recentCycles(limit: 4, on: region)
            guard !Task.isCancelled, regionRevision == revision, inputs.region == region else { return }
            if recent.contains(where: { ($0.savedAt ?? .distantPast) >= startedAt }) {
                inputs.companion.isOffline = false
            }
            let current = recent.first { $0.startsAt <= startedAt && startedAt < $0.endsAt } ?? recent.first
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
        guard !key.isEmpty else { return }
        await loadCompanionDetail(key, loading: \.loadingBossKeys, savedAt: \BossIntel.savedAt) {
            try await self.companionClients.bossIntel.boss(named: name)
        } publish: { state, entry in
            state.store(boss: entry, lookupKey: key)
        }
    }

    public func loadWEngine(id: Int?, name: String) async {
        let key = id.map { "id:\($0)" } ?? "name:\(CodexKey.normalize(name))"
        await loadCompanionDetail(key, loading: \.loadingWEngineKeys, savedAt: \WEngineCodexEntry.savedAt) {
            let tables = await self.enkaTables.tables
            let client = self.companionClients.gearCodex(for: self.inputs.catalog, tables: tables)
            return if let id {
                try await client.wEngine(id: id)
            } else {
                try await client.wEngine(named: name)
            }
        } publish: { state, entry in
            state.store(wEngine: entry)
        }
    }

    public func loadDriveDisc(id: Int?, name: String) async {
        let key = id.map { "id:\($0)" } ?? "name:\(CodexKey.normalize(name))"
        await loadCompanionDetail(key, loading: \.loadingDriveDiscKeys, savedAt: \DriveDiscCodexEntry.savedAt) {
            let tables = await self.enkaTables.tables
            let client = self.companionClients.gearCodex(for: self.inputs.catalog, tables: tables)
            return if let id {
                try await client.driveDiscSet(id: id)
            } else {
                try await client.driveDiscSet(named: name)
            }
        } publish: { state, entry in
            state.store(driveDisc: entry)
        }
    }

    private func loadCompanionDetail<Entry>(
        _ lookup: String, loading: WritableKeyPath<PublicCompanionState, Set<String>>, savedAt: KeyPath<Entry, Date?>,
        read: @escaping () async throws -> Entry?, publish: @escaping (inout PublicCompanionState, Entry) -> Void
    ) async {
        guard !Task.isCancelled else { return }
        let key = CompanionDetailLoadKey(loading: loading, lookup: lookup)
        if let task = companionDetailTasks[key] {
            await task.value
            return
        }
        let revision = accountRevision
        let startedAt = services.now()
        inputs.companion[keyPath: loading].insert(lookup)
        // The station owns the read so replacing a sheet only cancels that sheet's waiter.
        let task = Task {
            defer {
                if accountRevision == revision {
                    companionDetailTasks.removeValue(forKey: key)
                    inputs.companion[keyPath: loading].remove(lookup)
                }
            }
            guard !Task.isCancelled else { return }
            do {
                guard let entry = try await read(), !Task.isCancelled, accountRevision == revision else { return }
                publish(&inputs.companion, entry)
                if let date = entry[keyPath: savedAt], date >= startedAt { inputs.companion.isOffline = false }
            } catch {
                if !Task.isCancelled, accountRevision == revision, Self.isNetworkOffline(error) {
                    inputs.companion.isOffline = true
                }
            }
        }
        companionDetailTasks[key] = task
        await task.value
    }

    func cancelCompanionDetailLoads() {
        for (key, task) in companionDetailTasks {
            task.cancel()
            inputs.companion[keyPath: key.loading].remove(key.lookup)
        }
        companionDetailTasks.removeAll()
    }

    func loadBangbooDepth(named name: String) async -> CompanionDetail<BangbooDepthBoard> {
        let tables = await enkaTables.tables
        let client = companionClients.gearCodex(for: inputs.catalog, tables: tables)
        return await readCompanionDetail {
            guard let entry = try await client.bangboo(named: name, allowCatalogFallback: false),
                  let board = BangbooDepthBoard(entry) else { return nil }
            return (board, entry.savedAt)
        }
    }

    func loadBuildKit(named name: String) async -> CompanionDetail<AgentKitCodexEntry> {
        let client: AgentKitClient
        #if DEBUG
        if AgentDrawerFixture.board == "04.5", inputs.remoteArt {
            let savedAt = PublicFixture.at(day: 3, hour: 21, minute: 40)
            client = AgentKitClient(session: services.session, apiURL: services.wikiAPIURL,
                                    cacheDirectory: services.companionCacheDirectory, catalog: inputs.catalog,
                                    now: { savedAt })
        } else {
            client = companionClients.agentKit(for: inputs.catalog)
        }
        #else
        client = companionClients.agentKit(for: inputs.catalog)
        #endif
        return await readCompanionDetail {
            let entry = try await client.agent(named: name)
            return (entry, entry.savedAt)
        }
    }

    func loadBangbooKit(named name: String) async -> CompanionDetail<BangbooCodexEntry> {
        let tables = await enkaTables.tables
        let client: GearCodexClient
        #if DEBUG
        if AgentDrawerFixture.board == "04.12", inputs.remoteArt {
            let savedAt = PublicFixture.at(day: 3, hour: 21, minute: 40)
            client = GearCodexClient(cacheDirectory: services.companionCacheDirectory, session: services.session,
                                     apiURL: services.wikiAPIURL, catalog: inputs.catalog, tables: tables,
                                     now: { savedAt })
        } else {
            client = companionClients.gearCodex(for: inputs.catalog, tables: tables)
        }
        #else
        client = companionClients.gearCodex(for: inputs.catalog, tables: tables)
        #endif
        return await readCompanionDetail {
            guard let entry = try await client.bangboo(named: name, allowCatalogFallback: false) else { return nil }
            return (entry, entry.savedAt)
        }
    }

    func loadAgentKit(named name: String) async -> CompanionDetail<AgentKitBoard> {
        let client = companionClients.agentKit(for: inputs.catalog)
        return await readCompanionDetail {
            let entry = try await client.agent(named: name)
            guard let board = AgentKitBoard(entry) else { return nil }
            return (board, entry.savedAt)
        }
    }

    func loadShiyuFrontiers(cycleID: String? = nil) async -> CompanionDetail<ShiyuFrontierBoard> {
        let client = companionClients.shiyuCycles
        let region = inputs.region
        return await readCompanionDetail {
            let brief = if let cycleID {
                try await client.cycle(id: cycleID, on: region)
            } else {
                try await client.currentCycle(on: region)
            }
            guard let brief else { return nil }
            return (ShiyuFrontierBoard(brief), brief.savedAt)
        }
    }

    private func readCompanionDetail<Value>(
        _ read: () async throws -> (Value, Date?)?
    ) async -> CompanionDetail<Value> {
        let startedAt = services.now()
        do {
            guard let (value, savedAt) = try await read() else { return .unavailable(offline: false) }
            if let savedAt, savedAt >= startedAt {
                inputs.companion.isOffline = false
            }
            return .ready(value, cachedAt: savedAt.flatMap { $0 < startedAt ? $0 : nil })
        } catch {
            return .unavailable(offline: Self.isNetworkOffline(error))
        }
    }

    public func loadRiduStroll() async {
        guard !Task.isCancelled else { return }
        let clients = companionClients
        clients.riduStrollReaders += 1
        if clients.riduStrollReaders == 1 { inputs.companion.isLoadingRiduStroll = true }
        defer {
            clients.riduStrollReaders -= 1
            if clients.riduStrollReaders == 0 { inputs.companion.isLoadingRiduStroll = false }
        }
        guard let catalog = try? await clients.riduStroll.catalog(), !Task.isCancelled else { return }
        inputs.companion.riduStroll = catalog
    }

    public func loadEventArtwork(for events: [GameEvent], fallback: URL? = nil) async {
        let client = companionClients.eventArtwork
        var staticBatch: [(id: String, urls: [URL])] = []
        var dynamicEvents: [GameEvent] = []
        for event in events {
            if let cover = event.cover, EventArtwork.isStatic(cover) {
                staticBatch.append((event.id, event.artworkCandidates(fallback: fallback)))
            } else {
                dynamicEvents.append(event)
            }
        }
        if !staticBatch.isEmpty {
            var companion = inputs.companion
            for entry in staticBatch {
                companion.store(eventArtwork: entry.urls, for: entry.id)
            }
            inputs.companion = companion
        }
        for event in dynamicEvents {
            guard !Task.isCancelled else { return }
            guard !inputs.companion.loadingEventArtworkIDs.contains(event.id) else { continue }
            inputs.companion.loadingEventArtworkIDs.insert(event.id)
            let urls = await client.candidates(for: event, fallback: fallback)
            guard !Task.isCancelled else {
                inputs.companion.loadingEventArtworkIDs.remove(event.id)
                return
            }
            var companion = inputs.companion
            companion.loadingEventArtworkIDs.remove(event.id)
            companion.store(eventArtwork: urls, for: event.id)
            inputs.companion = companion
        }
    }

    private static func isNetworkOffline(_ error: any Error) -> Bool {
        if let catalogError = error as? CatalogError {
            switch catalogError {
            case .offline:
                return true
            case .transport(let code):
                return [.notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost,
                        .cannotFindHost, .dataNotAllowed, .internationalRoamingOff].contains(code)
            default:
                return false
            }
        }
        if let urlError = error as? URLError {
            return [.notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost,
                    .cannotFindHost, .dataNotAllowed, .internationalRoamingOff].contains(urlError.code)
        }
        return false
    }
}
