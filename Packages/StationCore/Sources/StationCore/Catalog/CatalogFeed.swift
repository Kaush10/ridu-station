import Foundation

public enum CatalogError: Error, Hashable, Sendable {
    case offline
    case transport(URLError.Code)
    case httpStatus(Int)
    case malformed
    case unsupportedSchema(Int)
    case invalid(CatalogViolation)
    case stale(remote: Date, current: Date)
}

public enum CatalogViolation: Hashable, Sendable {
    case invalidBuildOverride(AgentID)
    case duplicateAgent(AgentID)
    case duplicateWEngine(Int)
    case duplicateBangboo(String)
    case duplicateDiscSet(Int)
    case unpairedCleanupDomain(DiscSet.CleanupDomain)
    case unknownComingAgent(AgentID)
    case duplicateCode(String)
    case unknownCombatAgent(AgentID)
    case duplicateCombatBoss(String)
    case duplicateEndgameBoss(String)
}

public enum CatalogOrigin: Hashable, Sendable {
    case live(fetchedAt: Date)
    case bundled(fallbackFrom: CatalogError?)
}

public struct CatalogFeed<Content: Sendable>: Sendable {
    public let content: Content
    public let origin: CatalogOrigin

    public init(content: Content, origin: CatalogOrigin) {
        self.content = content
        self.origin = origin
    }
}

extension CatalogFeed: Equatable where Content: Equatable {}

/// A feed's last live bytes on disk, dated by the file's modification time.
enum CatalogCache {
    static func keep(_ data: Data, at url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    static func read(_ url: URL) -> (Data, Date)? {
        guard let data = try? Data(contentsOf: url),
              let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        else { return nil }
        return (data, modified)
    }
}

enum CatalogHTTP {
    static func get(_ request: URLRequest, session: URLSession) async throws(CatalogError) -> Data {
        try await response(for: request, session: session).0
    }

    static func response(for request: URLRequest, session: URLSession, allowNotModified: Bool = false)
        async throws(CatalogError) -> (Data, HTTPURLResponse) {
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await session.httpData(for: request)
        } catch let error as URLError {
            if error.code != .cancelled { StationLog.record(.network(.catalogRequestFailed)) }
            throw error.meansOffline ? .offline : .transport(error.code)
        } catch {
            if !Task.isCancelled { StationLog.record(.network(.catalogRequestFailed)) }
            throw .transport(.unknown)
        }
        guard (200..<300).contains(response.statusCode) || (allowNotModified && response.statusCode == 304) else {
            StationLog.record(.network(.catalogRequestFailed))
            throw .httpStatus(response.statusCode)
        }
        return (data, response)
    }
}

enum CatalogResource {
    static func data(_ name: String) -> Data {
        guard let url = Bundle.module.resourceURL?.appending(path: "Bundled/Catalog/\(name)"),
              let data = try? Data(contentsOf: url)
        else { preconditionFailure("Missing bundled resource Catalog/\(name)") }
        return data
    }
}
