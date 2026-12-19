import Foundation

public struct StationStatus: Hashable, Codable, Sendable {
    public static let schemaVersion = 1

    public struct Notice: Hashable, Codable, Sendable, Identifiable {
        public enum Severity: String, Hashable, Codable, Sendable {
            case info
            case warning
            case critical
            case unknown

            public init(from decoder: Decoder) throws {
                let raw = try decoder.singleValueContainer().decode(String.self)
                self = Self(rawValue: raw) ?? .unknown
            }
        }

        public let id: String
        public let title: String
        public let message: String
        public let severity: Severity
        public let url: URL?
        public let startsAt: Date?
        public let endsAt: Date?
        public let minAppVersion: String?
        public let maxAppVersion: String?

        public init(id: String, title: String, message: String, severity: Severity = .info,
                    url: URL? = nil, startsAt: Date? = nil, endsAt: Date? = nil,
                    minAppVersion: String? = nil, maxAppVersion: String? = nil) {
            self.id = id
            self.title = title
            self.message = message
            self.severity = severity
            self.url = url
            self.startsAt = startsAt
            self.endsAt = endsAt
            self.minAppVersion = minAppVersion
            self.maxAppVersion = maxAppVersion
        }

        public func isActive(at now: Date, appVersion: String? = nil) -> Bool {
            if let startsAt, now < startsAt { return false }
            if let endsAt, now >= endsAt { return false }
            if let appVersion {
                if let minAppVersion, StationStatus.compareVersions(appVersion, minAppVersion) == .orderedAscending {
                    return false
                }
                if let maxAppVersion, StationStatus.compareVersions(appVersion, maxAppVersion) == .orderedDescending {
                    return false
                }
            }
            return true
        }

        private enum CodingKeys: String, CodingKey {
            case id, title, message, severity, url, startsAt, endsAt, minAppVersion, maxAppVersion
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let id = try c.decode(String.self, forKey: .id).trimmingCharacters(in: .whitespacesAndNewlines)
            let title = try c.decode(String.self, forKey: .title).trimmingCharacters(in: .whitespacesAndNewlines)
            let message = try c.decode(String.self, forKey: .message).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, !title.isEmpty, !message.isEmpty else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Empty notice field"))
            }
            let severity = (try? c.decodeIfPresent(Severity.self, forKey: .severity)) ?? .info
            let rawURL = try? c.decodeIfPresent(String.self, forKey: .url)
            let url = rawURL.flatMap(CompanionURL.https)
            let startsAt = try? c.decodeIfPresent(Date.self, forKey: .startsAt)
            let endsAt = try? c.decodeIfPresent(Date.self, forKey: .endsAt)
            if let startsAt, let endsAt, startsAt >= endsAt {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Notice window inverted"))
            }
            let minAppVersion = (try? c.decodeIfPresent(String.self, forKey: .minAppVersion))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .flatMap { $0.isEmpty ? nil : $0 }
            let maxAppVersion = (try? c.decodeIfPresent(String.self, forKey: .maxAppVersion))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .flatMap { $0.isEmpty ? nil : $0 }
            self.init(id: id, title: title, message: message, severity: severity, url: url,
                      startsAt: startsAt, endsAt: endsAt, minAppVersion: minAppVersion, maxAppVersion: maxAppVersion)
        }
    }

    public let schemaVersion: Int
    public let generatedAt: Date?
    public let minSupportedVersion: String?
    public let notices: [Notice]
    public let featureFlags: [String: Bool]

    public static let `default` = StationStatus(schemaVersion: schemaVersion, generatedAt: nil,
                                                minSupportedVersion: nil, notices: [], featureFlags: [:])

    public init(schemaVersion: Int = Self.schemaVersion, generatedAt: Date? = nil,
                minSupportedVersion: String? = nil, notices: [Notice] = [],
                featureFlags: [String: Bool] = [:]) {
        self.schemaVersion = schemaVersion
        self.generatedAt = generatedAt
        self.minSupportedVersion = minSupportedVersion
        self.notices = notices
        self.featureFlags = featureFlags
    }

    public func isEnabled(_ flag: String, default fallback: Bool = false) -> Bool {
        featureFlags[flag] ?? fallback
    }

    public func activeNotices(at now: Date, appVersion: String? = nil) -> [Notice] {
        notices.filter { $0.isActive(at: now, appVersion: appVersion) }
    }

    public func requiresUpdate(appVersion: String) -> Bool {
        guard let minSupportedVersion else { return false }
        return Self.compareVersions(appVersion, minSupportedVersion) == .orderedAscending
    }

    public static func decode(_ data: Data) throws(CatalogError) -> StationStatus {
        do {
            return try CatalogJSON.decoder.decode(StationStatus.self, from: data)
        } catch let error as CatalogError {
            throw error
        } catch {
            throw .malformed
        }
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, generatedAt, minSupportedVersion, notices, featureFlags
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let version = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? Self.schemaVersion
        guard version == Self.schemaVersion else { throw CatalogError.unsupportedSchema(version) }
        let generatedAt = try c.decodeIfPresent(Date.self, forKey: .generatedAt)
        let minSupportedVersion = (try? c.decodeIfPresent(String.self, forKey: .minSupportedVersion))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { $0.isEmpty ? nil : $0 }
        let notices = try c.lossyArray(Notice.self, forKey: .notices)
        var flags: [String: Bool] = [:]
        if c.contains(.featureFlags), try !c.decodeNil(forKey: .featureFlags) {
            let flagContainer = try c.nestedContainer(keyedBy: StringCodingKey.self, forKey: .featureFlags)
            for key in flagContainer.allKeys {
                if let value = try? flagContainer.decode(Bool.self, forKey: key) {
                    flags[key.stringValue] = value
                }
            }
        }
        self.init(schemaVersion: version, generatedAt: generatedAt, minSupportedVersion: minSupportedVersion,
                  notices: notices, featureFlags: flags)
    }

    static func compareVersions(_ lhs: String, _ rhs: String) -> ComparisonResult {
        func normalizedSegments(_ version: String) -> [Substring] {
            version.split(separator: ".", omittingEmptySubsequences: false).map { segment in
                segment.prefix(while: { $0.isASCII && $0.isNumber }).drop(while: { $0 == "0" })
            }
        }
        let leftParts = normalizedSegments(lhs)
        let rightParts = normalizedSegments(rhs)
        let count = max(leftParts.count, rightParts.count)
        let zero = Substring()
        for index in 0..<count {
            let l = index < leftParts.count ? leftParts[index] : zero
            let r = index < rightParts.count ? rightParts[index] : zero
            if l.count != r.count {
                return l.count < r.count ? .orderedAscending : .orderedDescending
            }
            if l < r { return .orderedAscending }
            if l > r { return .orderedDescending }
        }
        return .orderedSame
    }
}

// style: allow-unwired(GAR-48, expires: 2027-01-31)
public struct StationStatusClient: Sendable {
    public static let defaultOTAURL = CatalogOTA.url("status-v1.json")

    private let session: URLSession
    private let now: @Sendable () -> Date
    private let urls: [URL]
    private let maxFutureSkew: TimeInterval

    public init(session: URLSession, now: @escaping @Sendable () -> Date = { Date() },
                url: URL = defaultOTAURL, fallbackURLs: [URL] = [],
                maxFutureSkew: TimeInterval = CatalogFreshness.defaultMaxFutureSkew) {
        self.session = session
        self.now = now
        self.urls = CatalogOTA.deduplicated([url] + fallbackURLs.map(Optional.some))
        self.maxFutureSkew = maxFutureSkew
    }

    /// Fetches the operational status manifest using ordered failover:
    /// OTA primary -> optional fallback URLs -> last-known-good disk cache -> safe default status.
    /// Never throws or blocks launch when offline or unavailable.
    public func fetch(caching cache: URL? = nil) async -> CatalogFeed<StationStatus> {
        let cachedEntry = cache.flatMap { Self.readCachedEntry(at: $0, now: now(), maxFutureSkew: maxFutureSkew) }
        var lastError: CatalogError?

        for sourceURL in urls {
            do throws(CatalogError) {
                let etag = cachedEntry?.metadata?.source == sourceURL ? cachedEntry?.metadata?.etag : nil
                var request = URLRequest(url: sourceURL, cachePolicy: .reloadIgnoringLocalCacheData)
                request.setValue(etag, forHTTPHeaderField: "If-None-Match")
                let (data, response) = try await CatalogHTTP.response(for: request, session: session,
                                                                      allowNotModified: etag != nil)
                let responseTag = response.value(forHTTPHeaderField: "ETag")
                if response.statusCode == 304, let cachedEntry, let cache {
                    let fetchedAt = now()
                    CatalogCache.updateMetadata(at: cache, source: sourceURL, etag: responseTag ?? etag,
                                                fetchedAt: fetchedAt, generatedAt: cachedEntry.metadata?.generatedAt)
                    return CatalogFeed(content: cachedEntry.status, origin: .live(fetchedAt: fetchedAt))
                }

                let status = try StationStatus.decode(data)
                let fetchedAt = now()
                if let generatedAt = status.generatedAt {
                    try CatalogFreshness.validate(remote: generatedAt, current: cachedEntry?.metadata?.generatedAt,
                                                  now: fetchedAt, maxFutureSkew: maxFutureSkew)
                }
                if let cache {
                    CatalogCache.keep(data, at: cache, source: sourceURL, etag: responseTag,
                                      fetchedAt: fetchedAt, generatedAt: status.generatedAt)
                }
                return CatalogFeed(content: status, origin: .live(fetchedAt: fetchedAt))
            } catch {
                lastError = error
            }
        }

        if let cachedEntry {
            return CatalogFeed(content: cachedEntry.status, origin: .live(fetchedAt: cachedEntry.fetchedAt))
        }
        return CatalogFeed(content: .default, origin: .bundled(fallbackFrom: lastError))
    }

    /// The last live status kept at `cache`, dated when it was fetched. Nil when absent, corrupt, or skewed beyond
    /// the allowed future tolerance.
    public static func cached(at cache: URL, now: Date = Date(),
                              maxFutureSkew: TimeInterval = CatalogFreshness.defaultMaxFutureSkew)
        -> CatalogFeed<StationStatus>? {
        guard let entry = readCachedEntry(at: cache, now: now, maxFutureSkew: maxFutureSkew) else { return nil }
        return CatalogFeed(content: entry.status, origin: .live(fetchedAt: entry.fetchedAt))
    }

    private static func readCachedEntry(at cache: URL, now: Date = Date(),
                                        maxFutureSkew: TimeInterval = CatalogFreshness.defaultMaxFutureSkew)
        -> (status: StationStatus, fetchedAt: Date, metadata: CatalogCache.Metadata?)? {
        guard let entry = CatalogCache.readEntry(cache),
              let status = try? StationStatus.decode(entry.data)
        else { return nil }
        if let generatedAt = status.generatedAt,
           (try? CatalogFreshness.validate(remote: generatedAt, current: nil,
                                           now: now, maxFutureSkew: maxFutureSkew)) == nil {
            return nil
        }
        if let recordedGeneratedAt = entry.metadata?.generatedAt,
           (try? CatalogFreshness.validate(remote: recordedGeneratedAt, current: nil,
                                           now: now, maxFutureSkew: maxFutureSkew)) == nil {
            return nil
        }
        return (status, entry.fetchedAt, entry.metadata)
    }
}
