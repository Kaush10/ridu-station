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
        get { defaults.string(forKey: scope.sortKey) }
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
