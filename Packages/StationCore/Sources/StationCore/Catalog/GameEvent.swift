import Foundation

public enum EventKind: Hashable, Codable, Sendable {
    public enum DoubleDrop: String, Hashable, Codable, Sendable {
        case areaPatrol
        case combatSimulation
        case routineCleanup
    }

    case doubleDrop(DoubleDrop)
    case login
    case combat
    case minigame
    case shop
    case story
    case other

    private enum CodingKeys: String, CodingKey {
        case doubleDrop, login, combat, minigame, shop, story, other
    }

    private enum AssociatedKeys: String, CodingKey {
        case _0
    }

    public init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(),
           let raw = try? single.decode(String.self) {
            switch raw {
            case "login": self = .login
            case "combat": self = .combat
            case "minigame": self = .minigame
            case "shop": self = .shop
            case "story": self = .story
            case "other": self = .other
            case "areaPatrol": self = .doubleDrop(.areaPatrol)
            case "combatSimulation": self = .doubleDrop(.combatSimulation)
            case "routineCleanup": self = .doubleDrop(.routineCleanup)
            default: self = .other
            }
            return
        }

        let container = try decoder.container(keyedBy: StringCodingKey.self)
        guard let key = container.allKeys.first else {
            self = .other
            return
        }
        switch key.stringValue {
        case "doubleDrop":
            if let nested = try? container.nestedContainer(keyedBy: AssociatedKeys.self, forKey: key),
               let raw = try? nested.decode(String.self, forKey: ._0),
               let target = DoubleDrop(rawValue: raw) {
                self = .doubleDrop(target)
            } else {
                self = .other
            }
        case "login": self = .login
        case "combat": self = .combat
        case "minigame": self = .minigame
        case "shop": self = .shop
        case "story": self = .story
        default: self = .other
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .doubleDrop(let target):
            var nested = container.nestedContainer(keyedBy: AssociatedKeys.self, forKey: .doubleDrop)
            try nested.encode(target, forKey: ._0)
        case .login:
            _ = container.nestedContainer(keyedBy: AssociatedKeys.self, forKey: .login)
        case .combat:
            _ = container.nestedContainer(keyedBy: AssociatedKeys.self, forKey: .combat)
        case .minigame:
            _ = container.nestedContainer(keyedBy: AssociatedKeys.self, forKey: .minigame)
        case .shop:
            _ = container.nestedContainer(keyedBy: AssociatedKeys.self, forKey: .shop)
        case .story:
            _ = container.nestedContainer(keyedBy: AssociatedKeys.self, forKey: .story)
        case .other:
            _ = container.nestedContainer(keyedBy: AssociatedKeys.self, forKey: .other)
        }
    }
}

public struct GameEvent: Hashable, Codable, Sendable {
    public let id: String
    public let name: String
    public let kind: EventKind
    public let window: EventWindow
    public let rewards: [String]
    public let summary: String
    public let cover: URL?
}

extension GameEvent {
    private enum CodingKeys: String, CodingKey {
        case id, name, kind, window, rewards, summary, cover
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        kind = (try? c.decodeIfPresent(EventKind.self, forKey: .kind)) ?? .other
        window = try c.decode(EventWindow.self, forKey: .window)
        rewards = try c.decodeIfPresent([String].self, forKey: .rewards) ?? []
        summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
        cover = try? c.decodeIfPresent(URL.self, forKey: .cover)
    }

    public var start: EventTime { window.start }
    public var end: EventTime { window.end }
}
