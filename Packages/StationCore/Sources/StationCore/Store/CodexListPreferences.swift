import Foundation

public enum CodexListLayout: String, Codable, Sendable {
    case gallery, ledger
}

public enum CodexListScope: Hashable, Sendable {
    public enum Category: String, CaseIterable, Sendable {
        case bosses, wEngines, driveDiscs, bangboos, agents

        public var groupByKey: String? {
            switch self {
            case .bosses, .wEngines: "codex.groupBy.\(rawValue)"
            case .driveDiscs, .bangboos, .agents: nil
            }
        }

        public var equippedOnlyKey: String? {
            self == .wEngines ? "codex.equippedOnly.wEngines" : nil
        }
    }

    case agents, bangboos
    case codex(Category)

    public var layoutKey: String {
        switch self {
        case .agents: "agents.layout.agents"
        case .bangboos: "agents.layout.bangboos"
        case .codex(let category): "codex.layout.\(category.rawValue)"
        }
    }

    public var sortKey: String { layoutKey + ".sort" }
}

@MainActor
public struct CodexListPreferences {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public subscript(layout scope: CodexListScope) -> CodexListLayout {
        get { defaults.string(forKey: scope.layoutKey).flatMap(CodexListLayout.init(rawValue:)) ?? .gallery }
        nonmutating set { defaults.set(newValue.rawValue, forKey: scope.layoutKey) }
    }

    public subscript(sort scope: CodexListScope) -> String? {
        get { defaults.object(forKey: scope.sortKey) as? String }
        nonmutating set { defaults.set(newValue, forKey: scope.sortKey) }
    }

    public subscript(groupBy category: CodexListScope.Category) -> String? {
        get { category.groupByKey.flatMap(defaults.string(forKey:)) }
        nonmutating set {
            if let key = category.groupByKey { defaults.set(newValue, forKey: key) }
        }
    }

    public subscript(equippedOnly category: CodexListScope.Category) -> Bool {
        get { category.equippedOnlyKey.map(defaults.bool(forKey:)) ?? false }
        nonmutating set {
            if let key = category.equippedOnlyKey { defaults.set(newValue, forKey: key) }
        }
    }
}

public struct CodexListSession: Sendable {
    public var category: CodexListScope.Category
    public var scrollAnchors: [CodexListScope: String] = [:]

    public init(category: CodexListScope.Category = .bosses) {
        self.category = category
    }
}

/// Keep transient data in one versioned value, independent of the original CF5 layout and sort keys.
public struct ListRestore: Codable, Equatable, Sendable {
    public enum Filters: Codable, Equatable, Sendable {
        case agents([AgentSearchToken])
        case codex([CodexSearchToken])
    }

    public var anchor: String? {
        didSet {
            if anchor != oldValue { anchorY = nil }
        }
    }
    public private(set) var anchorY: Double?
    public var text: String
    public var filters: Filters?

    public init(anchor: String? = nil, anchorY: Double? = nil, text: String = "", filters: Filters? = nil) {
        self.anchor = anchor
        self.text = text
        self.filters = filters
        setAnchor(anchor, y: anchorY)
    }

    public mutating func setAnchor(_ anchor: String?, y: Double? = nil) {
        self.anchor = anchor
        // A partially visible band can start below the point where its bottom would align with the viewport.
        anchorY = if anchor != nil, let y, y.isFinite, y >= 0 { y } else { nil }
    }

    private enum CodingKeys: String, CodingKey {
        case anchor, anchorY, text, filters
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(anchor: try values.decodeIfPresent(String.self, forKey: .anchor),
                  anchorY: try? values.decode(Double.self, forKey: .anchorY),
                  text: try values.decode(String.self, forKey: .text),
                  filters: try values.decodeIfPresent(Filters.self, forKey: .filters))
    }
}

extension CodexListPreferences {
    private struct Record: Codable {
        let version: Int
        let value: ListRestore
    }

    private struct CacheKey: Hashable {
        let defaults: ObjectIdentifier
        let key: String
    }

    private struct CacheEntry {
        let data: Data
        let value: ListRestore
    }

    private static var restoreCache: [CacheKey: CacheEntry] = [:]

    public subscript(restore scope: CodexListScope) -> ListRestore {
        get {
            let key = scope.layoutKey + ".restore"
            guard let data = defaults.data(forKey: key) else { return ListRestore() }
            let cacheKey = CacheKey(defaults: ObjectIdentifier(defaults), key: key)
            if let cached = Self.restoreCache[cacheKey], cached.data == data {
                return cached.value
            }
            guard let record = try? JSONDecoder().decode(Record.self, from: data),
                  record.version == 1 else { return ListRestore() }
            if Self.restoreCache.count >= 32 { Self.restoreCache.removeAll(keepingCapacity: true) }
            Self.restoreCache[cacheKey] = CacheEntry(data: data, value: record.value)
            return record.value
        }
        nonmutating set {
            let key = scope.layoutKey + ".restore"
            let cacheKey = CacheKey(defaults: ObjectIdentifier(defaults), key: key)
            if let cached = Self.restoreCache[cacheKey], cached.value == newValue,
               defaults.data(forKey: key) == cached.data {
                return
            }
            let record = Record(version: 1, value: newValue)
            if let data = try? JSONEncoder().encode(record) {
                defaults.set(data, forKey: key)
                if Self.restoreCache.count >= 32 { Self.restoreCache.removeAll(keepingCapacity: true) }
                Self.restoreCache[cacheKey] = CacheEntry(data: data, value: newValue)
            } else {
                defaults.set(nil, forKey: key)
                Self.restoreCache.removeValue(forKey: cacheKey)
            }
        }
    }
}
