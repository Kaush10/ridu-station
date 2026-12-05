import CryptoKit
import Foundation

actor CompanionCache<Value: Codable & Sendable> {
    private struct Entry: Codable {
        let value: Value
        let fetchedAt: Date
    }

    private let directory: URL
    private let freshFor: TimeInterval
    private let now: @Sendable () -> Date
    private var entries: [String: Entry] = [:]
    private var refreshes: [String: Task<Value, Error>] = [:]

    init(directory: URL, namespace: String, freshFor: TimeInterval, now: @escaping @Sendable () -> Date) {
        self.directory = directory.appending(path: namespace, directoryHint: .isDirectory)
        self.freshFor = freshFor
        self.now = now
    }

    func value(for key: String, staleWhileRevalidate: Bool = false,
               load: @escaping @Sendable () async throws -> Value) async throws -> Value {
        let url = file(for: key)
        let kept = entries[key] ?? read(from: url)
        entries[key] = kept
        if let kept, (0..<freshFor).contains(now().timeIntervalSince(kept.fetchedAt)) {
            return kept.value
        }

        let refresh: Task<Value, Error>
        if let running = refreshes[key] {
            refresh = running
        } else {
            refresh = Task { try await self.refresh(key, at: url, load: load) }
            refreshes[key] = refresh
        }

        if let kept, staleWhileRevalidate { return kept.value }
        do {
            return try await refresh.value
        } catch {
            if let kept { return kept.value }
            throw error
        }
    }

    private func refresh(_ key: String, at url: URL, load: @Sendable () async throws -> Value) async throws -> Value {
        defer { refreshes[key] = nil }
        let value = try await load()
        let entry = Entry(value: value, fetchedAt: now())
        entries[key] = entry
        if let data = try? JSONEncoder().encode(entry) {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
        return value
    }

    private func read(from url: URL) -> Entry? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Entry.self, from: data)
    }

    private func file(for key: String) -> URL {
        let name = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: name + ".json")
    }
}
