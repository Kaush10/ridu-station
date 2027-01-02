import Foundation
import Synchronization

public struct ArtManifest: Hashable, Codable, Sendable {
    public struct Entry: Hashable, Codable, Sendable {
        public let primary: URL
        public let fallbacks: [URL]
        public let circleIcon: URL?

        public init(primary: URL, fallbacks: [URL] = [], circleIcon: URL? = nil) {
            self.primary = primary
            self.fallbacks = fallbacks
            self.circleIcon = circleIcon.flatMap(CompanionURL.https)
        }

        public var urls: [URL] {
            var seen: Set<URL> = []
            return ([primary] + fallbacks).compactMap(CompanionURL.https).filter { seen.insert($0).inserted }
        }

        private enum CodingKeys: String, CodingKey {
            case url, primary, fallback, fallbacks, circleIcon
        }

        public init(from decoder: Decoder) throws {
            if let single = try? decoder.singleValueContainer() {
                if let url = try? single.decode(URL.self) {
                    self.primary = url
                    self.fallbacks = []
                    self.circleIcon = nil
                    return
                }
                if let list = try? single.decode([URL].self), let first = list.first {
                    self.primary = first
                    self.fallbacks = Array(list.dropFirst())
                    self.circleIcon = nil
                    return
                }
            }
            let container = try decoder.container(keyedBy: CodingKeys.self)
            guard let primary = try container.decodeIfPresent(URL.self, forKey: .url)
                ?? container.decodeIfPresent(URL.self, forKey: .primary) else {
                throw DecodingError.dataCorrupted(
                    .init(codingPath: decoder.codingPath, debugDescription: "Missing primary art URL")
                )
            }
            var extras = try container.decodeIfPresent([URL].self, forKey: .fallbacks) ?? []
            if let singleFallback = try container.decodeIfPresent(URL.self, forKey: .fallback) {
                extras.insert(singleFallback, at: 0)
            }
            self.primary = primary
            self.fallbacks = extras
            self.circleIcon = try container.decodeIfPresent(URL.self, forKey: .circleIcon)
                .flatMap(CompanionURL.https)
        }

        public func encode(to encoder: Encoder) throws {
            if fallbacks.isEmpty && circleIcon == nil {
                var single = encoder.singleValueContainer()
                try single.encode(primary)
            } else {
                var container = encoder.container(keyedBy: CodingKeys.self)
                try container.encode(primary, forKey: .url)
                if !fallbacks.isEmpty {
                    try container.encode(fallbacks, forKey: .fallbacks)
                }
                try container.encodeIfPresent(circleIcon, forKey: .circleIcon)
            }
        }
    }

    private struct BangbooWireEntry: Decodable {
        let entry: Entry
        let name: String?
        let icon: URL?

        private enum CodingKeys: String, CodingKey {
            case name, icon
        }

        init(from decoder: Decoder) throws {
            entry = try Entry(from: decoder)
            if let container = try? decoder.container(keyedBy: CodingKeys.self) {
                name = try container.decodeIfPresent(String.self, forKey: .name)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                icon = try container.decodeIfPresent(URL.self, forKey: .icon)
                    .flatMap(CompanionURL.https)
            } else {
                name = nil
                icon = nil
            }
        }
    }

    public var schemaVersion: Int
    public var updatedAt: Date?
    public var attributes: [String: Entry]
    public var specialties: [String: Entry]
    public var factions: [String: Entry]
    public var bangboos: [String: Entry]
    public var bangbooIcons: [String: Entry]
    public var materials: [String: Entry]
    public var agents: [String: Entry]
    public var wEngines: [String: Entry]
    public var discs: [String: Entry]
    public var bosses: [String: Entry]
    public var fallbacks: [String: [URL]]

    public init(
        schemaVersion: Int = 1,
        updatedAt: Date? = nil,
        attributes: [String: Entry] = [:],
        specialties: [String: Entry] = [:],
        factions: [String: Entry] = [:],
        bangboos: [String: Entry] = [:],
        bangbooIcons: [String: Entry] = [:],
        materials: [String: Entry] = [:],
        agents: [String: Entry] = [:],
        wEngines: [String: Entry] = [:],
        discs: [String: Entry] = [:],
        bosses: [String: Entry] = [:],
        fallbacks: [String: [URL]] = [:]
    ) {
        self.schemaVersion = schemaVersion
        self.updatedAt = updatedAt
        self.attributes = attributes
        self.specialties = specialties
        self.factions = factions
        self.bangboos = bangboos
        self.bangbooIcons = bangbooIcons
        self.materials = materials
        self.agents = agents
        self.wEngines = wEngines
        self.discs = discs
        self.bosses = bosses
        self.fallbacks = fallbacks
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, updatedAt, attributes, specialties, factions, bangboos, bangbooIcons
        case materials, agents, wEngines, discs, bosses, fallbacks
    }

    private enum DecodeCodingKeys: String, CodingKey {
        case schemaVersion, updatedAt, generatedAt, attributes, specialties, factions, bangboos, bangbooIcons
        case materials, agents, wEngines, discs, discSets, bosses, fallbacks
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: DecodeCodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        updatedAt = try Self.decodeDate(from: c, forKey: .updatedAt)
            ?? Self.decodeDate(from: c, forKey: .generatedAt)
        attributes = try c.decodeIfPresent([String: Entry].self, forKey: .attributes) ?? [:]
        specialties = try c.decodeIfPresent([String: Entry].self, forKey: .specialties) ?? [:]
        factions = try c.decodeIfPresent([String: Entry].self, forKey: .factions) ?? [:]
        let rawBangboos = try c.decodeIfPresent([String: BangbooWireEntry].self, forKey: .bangboos) ?? [:]
        var resolvedBangboos: [String: Entry] = [:]
        for (key, wire) in rawBangboos {
            resolvedBangboos[key] = wire.entry
        }
        var resolvedBangbooIcons = try c.decodeIfPresent([String: Entry].self, forKey: .bangbooIcons) ?? [:]
        for key in rawBangboos.keys.sorted() {
            guard let wire = rawBangboos[key] else { continue }
            let alias = wire.name.flatMap { $0.isEmpty ? nil : $0 }
            if let alias, resolvedBangboos[alias] == nil {
                resolvedBangboos[alias] = wire.entry
            }
            if let icon = wire.icon {
                let iconEntry = Entry(primary: icon)
                if resolvedBangbooIcons[key] == nil {
                    resolvedBangbooIcons[key] = iconEntry
                }
                if let alias, resolvedBangbooIcons[alias] == nil {
                    resolvedBangbooIcons[alias] = iconEntry
                }
            }
        }
        bangboos = resolvedBangboos
        bangbooIcons = resolvedBangbooIcons
        materials = try c.decodeIfPresent([String: Entry].self, forKey: .materials) ?? [:]
        agents = try c.decodeIfPresent([String: Entry].self, forKey: .agents) ?? [:]
        wEngines = try c.decodeIfPresent([String: Entry].self, forKey: .wEngines) ?? [:]
        let decodedDiscSets = try c.decodeIfPresent([String: Entry].self, forKey: .discSets) ?? [:]
        let decodedDiscs = try c.decodeIfPresent([String: Entry].self, forKey: .discs) ?? [:]
        discs = decodedDiscSets.merging(decodedDiscs) { _, explicit in explicit }
        bosses = try c.decodeIfPresent([String: Entry].self, forKey: .bosses) ?? [:]
        fallbacks = try c.decodeIfPresent([String: [URL]].self, forKey: .fallbacks) ?? [:]
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schemaVersion, forKey: .schemaVersion)
        try c.encodeIfPresent(updatedAt, forKey: .updatedAt)
        try c.encode(attributes, forKey: .attributes)
        try c.encode(specialties, forKey: .specialties)
        try c.encode(factions, forKey: .factions)
        try c.encode(bangboos, forKey: .bangboos)
        try c.encode(bangbooIcons, forKey: .bangbooIcons)
        try c.encode(materials, forKey: .materials)
        try c.encode(agents, forKey: .agents)
        try c.encode(wEngines, forKey: .wEngines)
        try c.encode(discs, forKey: .discs)
        try c.encode(bosses, forKey: .bosses)
        try c.encode(fallbacks, forKey: .fallbacks)
    }

    public static func decode(_ data: Data) throws -> ArtManifest {
        try JSONDecoder().decode(ArtManifest.self, from: data)
    }

    func urls(in map: [String: Entry], keys: [String]) -> [URL] {
        var collected: [URL] = []
        var seen: Set<URL> = []
        for key in keys where !key.isEmpty {
            if let entry = map[key] {
                for url in entry.urls {
                    if seen.insert(url).inserted { collected.append(url) }
                    if let urlFallbacks = fallbacks[url.absoluteString] {
                        for fallback in urlFallbacks.compactMap(CompanionURL.https) where seen.insert(fallback).inserted {
                            collected.append(fallback)
                        }
                    }
                }
            }
            if let keyFallbacks = fallbacks[key] {
                for fallback in keyFallbacks.compactMap(CompanionURL.https) where seen.insert(fallback).inserted {
                    collected.append(fallback)
                }
            }
        }
        return collected
    }

    private static func decodeDate(from container: KeyedDecodingContainer<DecodeCodingKeys>,
                                   forKey key: DecodeCodingKeys) throws -> Date? {
        if let iso = try? container.decodeIfPresent(String.self, forKey: key) {
            return parseISO8601(iso)
        }
        return try container.decodeIfPresent(Date.self, forKey: key)
    }

    private static func parseISO8601(_ value: String) -> Date? {
        if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(value) {
            return date
        }
        return try? Date.ISO8601FormatStyle().parse(value)
    }
}

public struct CodexArtwork: Sendable {
    public struct Asset: Codable, Sendable {
        public enum Format: String, Codable, Sendable {
            case png, jpeg, gif, webP
        }

        public let url: URL
        public let bytes: Data
        public let format: Format

        public init(url: URL, bytes: Data, format: Format) {
            self.url = url
            self.bytes = bytes
            self.format = format
        }
    }

    private struct Sources: Decodable {
        let attributes: [String: URL]
        let specialties: [String: URL]
        let factions: [String: URL]
        let bangboos: [String: URL]
        let bangbooIcons: [String: URL]
        let materials: [String: URL]
    }

    public static let maxAssetBytes = CompanionMediaValidator.defaultMaxAssetBytes
    private static let maxManifestBytes = 4 * 1024 * 1024

    private static let sources: Sources? = {
        guard let directory = Bundle.module.resourceURL else { return nil }
        let url = directory.appending(path: "Bundled/Catalog/codex-art-sources.json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        if let fast = parseSourcesFast(data) { return fast }
        guard let raw = try? JSONDecoder().decode(Sources.self, from: data) else { return nil }
        return Sources(
            attributes: raw.attributes.compactMapValues(CompanionURL.https),
            specialties: raw.specialties.compactMapValues(CompanionURL.https),
            factions: raw.factions.compactMapValues(CompanionURL.https),
            bangboos: raw.bangboos.compactMapValues(CompanionURL.https),
            bangbooIcons: raw.bangbooIcons.compactMapValues(CompanionURL.https),
            materials: raw.materials.compactMapValues(CompanionURL.https)
        )
    }()

    private static func parseSourcesFast(_ data: Data) -> Sources? {
        data.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            let count = bytes.count
            var i = 0

            @inline(__always) func skipWS() {
                while i < count {
                    let b = bytes[i]
                    if b == 0x20 || b == 0x0A || b == 0x0D || b == 0x09 { i &+= 1 } else { break }
                }
            }

            @inline(__always) func consume(_ byte: UInt8) -> Bool {
                skipWS()
                guard i < count, bytes[i] == byte else { return false }
                i &+= 1
                return true
            }

            func readString() -> String? {
                skipWS()
                guard i < count, bytes[i] == 0x22 else { return nil }
                i &+= 1
                let start = i
                var hasEscape = false
                while i < count {
                    let b = bytes[i]
                    if b == 0x22 {
                        let end = i
                        i &+= 1
                        if !hasEscape {
                            return String(validating: UnsafeBufferPointer(rebasing: bytes[start..<end]), as: UTF8.self)
                        }
                        var out: [UInt8] = []
                        out.reserveCapacity(end &- start)
                        var k = start
                        while k < end {
                            let c = bytes[k]
                            if c != 0x5C {
                                if c < 0x20 { return nil }
                                out.append(c)
                                k &+= 1
                                continue
                            }
                            k &+= 1
                            guard k < end else { return nil }
                            switch bytes[k] {
                            case 0x22: out.append(0x22)
                            case 0x5C: out.append(0x5C)
                            case 0x2F: out.append(0x2F)
                            case 0x6E: out.append(0x0A)
                            case 0x72: out.append(0x0D)
                            case 0x74: out.append(0x09)
                            default: return nil
                            }
                            k &+= 1
                        }
                        return String(validating: out, as: UTF8.self)
                    }
                    if b == 0x5C {
                        hasEscape = true
                        i &+= 2
                        continue
                    }
                    if b < 0x20 { return nil }
                    i &+= 1
                }
                return nil
            }

            func readURLMap() -> [String: URL]? {
                guard consume(0x7B) else { return nil }
                var map: [String: URL] = [:]
                if consume(0x7D) { return map }
                while true {
                    guard let k = readString(), consume(0x3A), let rawURL = readString(),
                          let parsed = URL(string: rawURL) else { return nil }
                    if let safe = CompanionURL.https(parsed) {
                        map[k] = safe
                    }
                    if consume(0x2C) { continue }
                    guard consume(0x7D) else { return nil }
                    return map
                }
            }

            guard consume(0x7B) else { return nil }
            var attributes: [String: URL]?
            var specialties: [String: URL]?
            var factions: [String: URL]?
            var bangboos: [String: URL]?
            var bangbooIcons: [String: URL]?
            var materials: [String: URL]?
            if !consume(0x7D) {
                while true {
                    guard let key = readString(), consume(0x3A) else { return nil }
                    switch key {
                    case "attributes": guard let m = readURLMap() else { return nil }; attributes = m
                    case "specialties": guard let m = readURLMap() else { return nil }; specialties = m
                    case "factions": guard let m = readURLMap() else { return nil }; factions = m
                    case "bangboos": guard let m = readURLMap() else { return nil }; bangboos = m
                    case "bangbooIcons": guard let m = readURLMap() else { return nil }; bangbooIcons = m
                    case "materials": guard let m = readURLMap() else { return nil }; materials = m
                    default: return nil
                    }
                    if consume(0x2C) { continue }
                    guard consume(0x7D) else { return nil }
                    break
                }
            }
            skipWS()
            guard i == count, let attributes, let specialties, let factions,
                  let bangboos, let bangbooIcons, let materials else { return nil }
            return Sources(attributes: attributes, specialties: specialties, factions: factions,
                           bangboos: bangboos, bangbooIcons: bangbooIcons, materials: materials)
        }
    }

    private static let overlay = Mutex<ArtManifest?>(nil)

    public static var manifestOverlay: ArtManifest? {
        overlay.withLock { $0 }
    }

    public static func setManifestOverlay(_ manifest: ArtManifest?) {
        overlay.withLock { $0 = manifest }
    }

    private let session: URLSession
    private let wiki: HoYoWikiArtwork
    private let media: CompanionCache<Asset>
    private let manifests: CompanionCache<ArtManifest>
    private let instanceManifest: ArtManifest?
    private let retryPolicy: CompanionRetryPolicy

    public init(cacheDirectory: URL = .cachesDirectory.appending(path: "StationCore", directoryHint: .isDirectory),
                session: URLSession = URLSession(configuration: .ephemeral)) {
        self.init(
            cacheDirectory: cacheDirectory,
            session: session,
            manifest: nil,
            maxMemoryEntries: 2,
            maxDiskBytes: CompanionCacheLimits.mediaMaxDiskBytes,
            negativeCacheTTL: CompanionCacheLimits.defaultNegativeCacheTTL,
            maxConcurrentLoads: CompanionCacheLimits.defaultMaxConcurrentLoads,
            retryPolicy: .default,
            now: { Date() }
        )
    }

    public init(cacheDirectory: URL = .cachesDirectory.appending(path: "StationCore", directoryHint: .isDirectory),
                session: URLSession = URLSession(configuration: .ephemeral),
                manifest: ArtManifest?,
                maxMemoryEntries: Int = 2,
                maxDiskBytes: Int = 64 * 1024 * 1024,
                negativeCacheTTL: TimeInterval = 90,
                maxConcurrentLoads: Int = 6,
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.init(
            cacheDirectory: cacheDirectory,
            session: session,
            manifest: manifest,
            maxMemoryEntries: maxMemoryEntries,
            maxDiskBytes: maxDiskBytes,
            negativeCacheTTL: negativeCacheTTL,
            maxConcurrentLoads: maxConcurrentLoads,
            retryPolicy: .default,
            now: now
        )
    }

    init(cacheDirectory: URL,
         session: URLSession,
         manifest: ArtManifest?,
         maxMemoryEntries: Int,
         maxDiskBytes: Int,
         negativeCacheTTL: TimeInterval,
         maxConcurrentLoads: Int,
         retryPolicy: CompanionRetryPolicy,
         now: @escaping @Sendable () -> Date) {
        self.session = session
        self.instanceManifest = manifest
        self.retryPolicy = retryPolicy
        wiki = HoYoWikiArtwork(session: session, directory: cacheDirectory, retryPolicy: retryPolicy,
                               negativeCacheTTL: negativeCacheTTL, now: now)
        media = CompanionCache(
            directory: cacheDirectory,
            namespace: "codex-artwork",
            freshFor: 30 * 86_400,
            maxMemoryEntries: maxMemoryEntries,
            maxDiskBytes: maxDiskBytes,
            negativeCacheTTL: negativeCacheTTL,
            maxConcurrentLoads: maxConcurrentLoads,
            now: now
        )
        manifests = CompanionCache(
            directory: cacheDirectory,
            namespace: "art-manifest-v1",
            freshFor: 3_600,
            maxMemoryEntries: 4,
            maxDiskBytes: CompanionCacheLimits.defaultMaxDiskBytes,
            negativeCacheTTL: negativeCacheTTL,
            maxConcurrentLoads: 2,
            now: now
        )
    }

    private var activeManifest: ArtManifest? {
        instanceManifest ?? Self.manifestOverlay
    }

    // MARK: - Static Lookups (Overlay + Bundled Fallback)

    public static func icon(for attribute: Attribute, subAttribute: CatalogAgent.SubAttribute? = nil) -> URL? {
        if let manifest = manifestOverlay {
            return iconURLs(for: attribute, subAttribute: subAttribute, manifest: manifest).first
        }
        if let sub = subAttribute, let bundled = sources?.attributes[sub.rawValue] {
            return bundled
        }
        return sources?.attributes[attribute.rawValue]
    }

    public static func icon(for specialty: Specialty) -> URL? {
        if let manifest = manifestOverlay {
            return iconURLs(for: specialty, manifest: manifest).first
        }
        return sources?.specialties[specialty.rawValue]
    }

    public static func icon(forFaction name: String) -> URL? {
        if let manifest = manifestOverlay {
            return iconURLs(forFaction: name, manifest: manifest).first
        }
        return sources?.factions[name]
    }

    public static func bangbooPortrait(_ bangboo: CatalogBangboo) -> URL? {
        if let manifest = manifestOverlay {
            return bangbooPortraitURLs(bangboo, manifest: manifest).first
        }
        return sources?.bangboos[bangboo.name] ?? bangboo.portrait.flatMap(CompanionURL.https)
    }

    /// The ZZZ Wiki's circular Bangboo icons are legible at inventory size.
    public static func bangbooIcon(_ bangboo: CatalogBangboo) -> URL? {
        if let manifest = manifestOverlay {
            return bangbooIconURLs(bangboo, manifest: manifest).first
        }
        return sources?.bangbooIcons[bangboo.name]
    }

    /// HoYoWiki's ZZZ material index (menu 14). Only the URLs ship with the catalog.
    public static func materialIcon(named name: String) -> URL? {
        if let manifest = manifestOverlay {
            return materialIconURLs(named: name, manifest: manifest).first
        }
        return sources?.materials[name]
    }

    public static func discFace(for set: DiscSet, detail: DriveDiscCodexEntry? = nil,
                                tables: EnkaTables = .bundled) -> URL? {
        if let manifest = manifestOverlay {
            return discFaceURLs(for: set, detail: detail, tables: tables, manifest: manifest).first
        }
        if let setIcon = set.iconURL.flatMap(CompanionURL.https) { return setIcon }
        if let detail, detail.id == set.id, let detailIcon = detail.iconURL.flatMap(CompanionURL.https) {
            return detailIcon
        }
        return tables.discSetIconURL(id: set.id).flatMap(CompanionURL.https)
    }

    public static func bossPortrait(named name: String, fallback: URL? = nil) -> URL? {
        if let manifest = manifestOverlay {
            return bossPortraitURLs(named: name, fallback: fallback, manifest: manifest).first
        }
        return fallback.flatMap(CompanionURL.https)
    }

    // MARK: - Instance Candidate URL Chains

    public func iconURLs(for attribute: Attribute, subAttribute: CatalogAgent.SubAttribute? = nil) -> [URL] {
        Self.iconURLs(for: attribute, subAttribute: subAttribute, manifest: activeManifest)
    }

    public func iconURLs(for specialty: Specialty) -> [URL] {
        Self.iconURLs(for: specialty, manifest: activeManifest)
    }

    public func iconURLs(forFaction name: String) -> [URL] {
        Self.iconURLs(forFaction: name, manifest: activeManifest)
    }

    public func bangbooPortraitURLs(_ bangboo: CatalogBangboo) -> [URL] {
        Self.bangbooPortraitURLs(bangboo, manifest: activeManifest)
    }

    public func bangbooIconURLs(_ bangboo: CatalogBangboo) -> [URL] {
        Self.bangbooIconURLs(bangboo, manifest: activeManifest)
    }

    public func materialIconURLs(named name: String) -> [URL] {
        Self.materialIconURLs(named: name, manifest: activeManifest)
    }

    public func agentPortraitURLs(for agent: CatalogAgent) -> [URL] {
        let manifest = activeManifest
        let keys = [String(agent.id.rawValue), agent.name, agent.fullName]
        var urls = manifest?.urls(in: manifest?.agents ?? [:], keys: keys) ?? []
        urls.append(agent.portrait)
        return Self.deduplicatedHTTPS(urls)
    }

    public func agentCircleIconURLs(for agent: CatalogAgent) -> [URL] {
        let agents = activeManifest?.agents
        let keys = [String(agent.id.rawValue), agent.name, agent.fullName]
        var urls = keys.compactMap { agents?[$0]?.circleIcon }
        urls.append(agent.circleIcon)
        return Self.deduplicatedHTTPS(urls)
    }

    public func wEngineIconURLs(for engine: CatalogWEngine) -> [URL] {
        let manifest = activeManifest
        let keys = [String(engine.id), engine.name]
        var urls = manifest?.urls(in: manifest?.wEngines ?? [:], keys: keys) ?? []
        urls.append(engine.icon)
        return Self.deduplicatedHTTPS(urls)
    }

    public func discFaceURLs(for set: DiscSet, detail: DriveDiscCodexEntry? = nil,
                             tables: EnkaTables = .bundled) -> [URL] {
        Self.discFaceURLs(for: set, detail: detail, tables: tables, manifest: activeManifest)
    }

    public func bossPortraitURLs(named name: String, fallback: URL? = nil) -> [URL] {
        Self.bossPortraitURLs(named: name, fallback: fallback, manifest: activeManifest)
    }

    // MARK: - Streaming & Caching

    public func wEngineDiscURL(for engine: CatalogWEngine) async throws -> URL? {
        try await wiki.interfaceAnimation(named: engine.name)
    }

    public func wEngineDisc(for engine: CatalogWEngine) async throws -> Asset? {
        guard let url = try await wEngineDiscURL(for: engine) else { return nil }
        try Task.checkCancellation()
        let asset = try await load(url)
        return asset.format == .gif || asset.format == .webP ? asset : nil
    }

    public static func canStillLoad(after error: any Error) -> Bool {
        switch error {
        case CompanionAssetError.httpStatus(let status), CatalogError.httpStatus(let status):
            status != 429 && CompanionHTTP.isRetryableStatus(status)
        case is DecodingError, is CancellationError: false
        default: !CompanionCacheLimits.defaultShouldNegativeCache(error)
        }
    }

    public func wEngineArt(for engine: CatalogWEngine, animated: Bool) async throws -> Asset {
        var discError: (any Error)?
        if animated {
            do {
                if let asset = try await wEngineDisc(for: engine) { return asset }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                discError = error
            }
        }
        return try await load(candidates: wEngineIconURLs(for: engine), after: discError)
    }

    public func load(_ url: URL) async throws -> Asset {
        guard Self.allowed(url) else { throw URLError(.unsupportedURL) }
        let session = session
        let retryPolicy = retryPolicy
        let asset = try await media.value(for: url.absoluteString, staleWhileRevalidate: true) {
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
            request.httpShouldHandleCookies = false
            let (bytes, response) = try await CompanionHTTP.data(for: request, session: session, retryPolicy: retryPolicy,
                                                                  accepts: Self.allowed)
            let format = try CompanionMediaValidator.validateImage(
                bytes: bytes,
                response: response,
                maxBytes: Self.maxAssetBytes
            )
            return Asset(url: url, bytes: bytes, format: format)
        }
        try Task.checkCancellation()
        return asset
    }

    /// Loads the first valid asset from an ordered list of primary + fallback URLs.
    public func load(candidates urls: [URL]) async throws -> Asset {
        try await load(candidates: urls, after: nil)
    }

    private func load(candidates urls: [URL], after priorError: (any Error)?) async throws -> Asset {
        var seen: Set<URL> = []
        var failure: any Error = priorError ?? CompanionAssetError.unsupportedURL
        for url in urls where seen.insert(url).inserted {
            try Task.checkCancellation()
            do {
                return try await load(url)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if !Self.canStillLoad(after: failure) { failure = error }
            }
        }
        throw failure
    }

    /// Fetches and caches an OTA `art-manifest-v1.json` overlay from an HTTPS endpoint.
    public func loadManifest(from url: URL) async throws -> ArtManifest {
        guard let https = CompanionURL.https(url) else { throw URLError(.unsupportedURL) }
        let session = session
        let retryPolicy = retryPolicy
        let manifest = try await manifests.value(for: https.absoluteString, staleWhileRevalidate: true) {
            var request = URLRequest(url: https, cachePolicy: .reloadIgnoringLocalCacheData)
            request.httpShouldHandleCookies = false
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            let (data, response) = try await CompanionHTTP.data(for: request, session: session, retryPolicy: retryPolicy)
            guard (200..<300).contains(response.statusCode) else {
                throw CompanionAssetError.httpStatus(response.statusCode)
            }
            guard !CompanionMediaValidator.isHTMLContentType(response) else {
                throw CompanionAssetError.invalidContentType(CompanionMediaValidator.mediaType(of: response) ?? "text/html")
            }
            guard !data.isEmpty, data.count <= Self.maxManifestBytes else {
                throw data.isEmpty ? CompanionAssetError.invalidPayload : CompanionAssetError.payloadTooLarge(data.count)
            }
            do {
                return try ArtManifest.decode(data)
            } catch {
                throw CompanionAssetError.invalidPayload
            }
        }
        try Task.checkCancellation()
        return manifest
    }

    public func purgeMemoryCache() async {
        await media.purgeMemoryCache()
        await manifests.purgeMemoryCache()
        await wiki.purgeMemoryCache()
    }

    public func diskUsageBytes() async -> Int {
        await media.diskUsageBytes() + manifests.diskUsageBytes() + wiki.diskUsageBytes()
    }

    // MARK: - Candidate Resolution Helpers

    private static func iconURLs(for attribute: Attribute, subAttribute: CatalogAgent.SubAttribute?,
                                 manifest: ArtManifest?) -> [URL] {
        var urls: [URL] = []
        if let sub = subAttribute {
            urls += manifest?.urls(in: manifest?.attributes ?? [:], keys: [sub.rawValue]) ?? []
            if let bundled = sources?.attributes[sub.rawValue] { urls.append(bundled) }
        }
        urls += manifest?.urls(in: manifest?.attributes ?? [:], keys: [attribute.rawValue]) ?? []
        if let bundled = sources?.attributes[attribute.rawValue] { urls.append(bundled) }
        return deduplicatedHTTPS(urls)
    }

    private static func iconURLs(for specialty: Specialty, manifest: ArtManifest?) -> [URL] {
        var urls = manifest?.urls(in: manifest?.specialties ?? [:], keys: [specialty.rawValue]) ?? []
        if let bundled = sources?.specialties[specialty.rawValue] { urls.append(bundled) }
        return deduplicatedHTTPS(urls)
    }

    private static func iconURLs(forFaction name: String, manifest: ArtManifest?) -> [URL] {
        var urls = manifest?.urls(in: manifest?.factions ?? [:], keys: [name]) ?? []
        if let bundled = sources?.factions[name] { urls.append(bundled) }
        return deduplicatedHTTPS(urls)
    }

    private static func bangbooPortraitURLs(_ bangboo: CatalogBangboo, manifest: ArtManifest?) -> [URL] {
        var keys = [bangboo.name]
        if let id = bangboo.id { keys.insert(String(id), at: 0) }
        var urls = manifest?.urls(in: manifest?.bangboos ?? [:], keys: keys) ?? []
        if let bundled = sources?.bangboos[bangboo.name] { urls.append(bundled) }
        if let catalogURL = bangboo.portrait { urls.append(catalogURL) }
        return deduplicatedHTTPS(urls)
    }

    private static func bangbooIconURLs(_ bangboo: CatalogBangboo, manifest: ArtManifest?) -> [URL] {
        var keys = [bangboo.name]
        if let id = bangboo.id { keys.insert(String(id), at: 0) }
        var urls = manifest?.urls(in: manifest?.bangbooIcons ?? [:], keys: keys) ?? []
        if let bundled = sources?.bangbooIcons[bangboo.name] { urls.append(bundled) }
        return deduplicatedHTTPS(urls)
    }

    private static func materialIconURLs(named name: String, manifest: ArtManifest?) -> [URL] {
        var urls = manifest?.urls(in: manifest?.materials ?? [:], keys: [name]) ?? []
        if let bundled = sources?.materials[name] { urls.append(bundled) }
        return deduplicatedHTTPS(urls)
    }

    private static func discFaceURLs(for set: DiscSet, detail: DriveDiscCodexEntry?, tables: EnkaTables,
                                     manifest: ArtManifest?) -> [URL] {
        let keys = [String(set.id), set.name]
        var urls = manifest?.urls(in: manifest?.discs ?? [:], keys: keys) ?? []
        if let setIcon = set.iconURL { urls.append(setIcon) }
        if let detail, detail.id == set.id, let detailIcon = detail.iconURL { urls.append(detailIcon) }
        if let tableIcon = tables.discSetIconURL(id: set.id) { urls.append(tableIcon) }
        return deduplicatedHTTPS(urls)
    }

    private static func bossPortraitURLs(named name: String, fallback: URL?, manifest: ArtManifest?) -> [URL] {
        let keys = [name, CatalogEndgame.Boss.key(name)]
        var urls = manifest?.urls(in: manifest?.bosses ?? [:], keys: keys) ?? []
        if let fallback { urls.append(fallback) }
        return deduplicatedHTTPS(urls)
    }

    private static func deduplicatedHTTPS(_ urls: [URL]) -> [URL] {
        var seen: Set<URL> = []
        return urls.compactMap(CompanionURL.https).filter { seen.insert($0).inserted }
    }

    static func allowed(_ url: URL) -> Bool {
        guard CompanionURL.https(url) != nil, let host = url.host()?.lowercased() else { return false }
        if [
            "enka.network",
            "static.wikia.nocookie.net",
            "fastcdn.hoyoverse.com",
            "upload-os-bbs.hoyolab.com",
        ].contains(host) { return true }

        return HoYoWikiArtwork.isCDN(url)
    }
}
