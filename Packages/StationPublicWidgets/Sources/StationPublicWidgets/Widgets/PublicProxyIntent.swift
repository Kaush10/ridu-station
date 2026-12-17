import AppIntents
import StationCore
import StationPublicUI
import Foundation

nonisolated public struct PublicProxyEntity: AppEntity {
    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Proxy"
    public static let defaultQuery = PublicProxyQuery()

    public let id: String
    public let nickname: String

    public init(id: String, nickname: String) {
        self.id = id
        self.nickname = nickname
    }

    public var uid: GameUID? { GameUID(rawValue: id) }

    public var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(uid.map(PublicWidgetFormat.maskedUID) ?? id)", subtitle: "\(nickname)")
    }
}

nonisolated public struct PublicProxyQuery: EntityQuery {
    public init() {}

    public func entities(for identifiers: [PublicProxyEntity.ID]) async throws -> [PublicProxyEntity] {
        Self.entities(in: PublicWidgetSource.live().snapshot).filter { identifiers.contains($0.id) }
    }

    public func suggestedEntities() async throws -> [PublicProxyEntity] {
        Self.entities(in: PublicWidgetSource.live().snapshot)
    }

    public func defaultResult() async -> PublicProxyEntity? {
        Self.defaultEntity(in: PublicWidgetSource.live().snapshot)
    }

    static func entities(in snapshot: PublicWidgetSnapshot?) -> [PublicProxyEntity] {
        (snapshot?.profiles ?? []).map { PublicProxyEntity(id: $0.id.rawValue, nickname: $0.account.nickname) }
    }

    static func defaultEntity(in snapshot: PublicWidgetSnapshot?) -> PublicProxyEntity? {
        snapshot?.selected.map { PublicProxyEntity(id: $0.id.rawValue, nickname: $0.account.nickname) }
    }
}

/// Which Proxy a widget shows. Left empty, it follows the Proxy selected in the app.
public struct PublicProxyIntent: WidgetConfigurationIntent {
    nonisolated public static let title: LocalizedStringResource = "Proxy"
    nonisolated public static let description = IntentDescription("Choose the Proxy this widget shows.")

    @Parameter(title: "Proxy")
    public var proxy: PublicProxyEntity?

    @Parameter(title: "Preset")
    public var preset: WidgetPresetEntity?

    nonisolated public init() {}
}

nonisolated public struct StationPublicWidgetsIntents: AppIntentsPackage {}

nonisolated public struct WidgetPresetEntity: AppEntity {
    public static let typeDisplayRepresentation: TypeDisplayRepresentation = "Preset"
    public static let defaultQuery = WidgetPresetQuery()
    public let id: UUID
    let name: String
    let kind: String

    public var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(kind)")
    }
}

public struct WidgetPresetQuery: EntityQuery {
    nonisolated public init() {}
    @IntentParameterDependency<PublicProxyIntent>(\.$proxy) var intent

    public func entities(for identifiers: [UUID]) async throws -> [WidgetPresetEntity] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    public func suggestedEntities() async throws -> [WidgetPresetEntity] {
        let uid = intent?.proxy.uid ?? PublicWidgetSource.live().snapshot?.selectedUID
        return WidgetLibrary().presets.filter { $0.uid == uid }.map {
            WidgetPresetEntity(id: $0.id, name: $0.name, kind: $0.kind.title)
        }
    }
}
