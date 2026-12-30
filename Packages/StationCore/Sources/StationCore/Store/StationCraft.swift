import Foundation

#if RIDU_PAID_PASS || DEBUG
public enum StationCollection: String, CaseIterable, Codable, Sendable {
    case icons = "App Icons"
    case frames = "Widget Frames"
    case skins = "Share Card Skins"
    case finishes = "Watch Finishes"

    public var productID: String {
        let suffix = switch self {
        case .icons: "icons"
        case .frames: "widgets.frames"
        case .skins: "share.finishes"
        case .finishes: "watch.finishes"
        }
        return "com.kaush.ridustation." + suffix
    }
}

public struct StationCraft: Equatable, Sendable {
    public static let pass = "com.kaush.ridustation.craft"
    public static let upgrade = pass + ".upgrade.icons"
    public static let supporter = StationCollection.icons.productID + ".supporter"
    public static let packs = ["studio", "signal", "optics", "arcade", "clubs", "orbit", "print", "fauna"]
        .map { StationCollection.icons.productID + "." + $0 }
    public static let products = StationCollection.allCases.map(\.productID) + [pass, upgrade, supporter] + packs

    public let collections: Set<StationCollection>
    public let hasPass: Bool

    public init(verified ids: Set<String>) {
        hasPass = !ids.isDisjoint(with: [Self.supporter, Self.pass, Self.upgrade])
        var grants = Set(StationCollection.allCases.filter { ids.contains($0.productID) })
        if !ids.isDisjoint(with: Self.packs) { grants.insert(.icons) }
        collections = hasPass ? Set(StationCollection.allCases) : grants
    }

    public var remaining: [StationCollection] { StationCollection.allCases.filter { !collections.contains($0) } }
    public var canUpgrade: Bool { !hasPass && collections.contains(.icons) && !remaining.isEmpty }

    public func bestOffer(prices: [String: Decimal]) -> String? {
        guard !remaining.isEmpty else { return nil }
        let bundle = canUpgrade ? Self.upgrade : Self.pass
        let items = remaining.compactMap { prices[$0.productID] }
        guard let price = prices[bundle], items.count == remaining.count,
              price < items.reduce(0, +) else { return nil }
        return bundle
    }
}
#endif

public enum WatchFinish: String, CaseIterable, Codable, Sendable {
    case stock = "Stock OLED"
    case anodized = "Anodized Dial"
    case crt = "CRT Phosphor Scope"
    case smoked = "Smoked Gauge"
    case chrono = "Knurled Chrono"
}

public enum PublicWidgetKind: String, CaseIterable, Codable, Sendable {
    case station = "StationPublic.Station"
    case endgame = "StationPublic.Endgame"

    public var title: String { self == .station ? "Station" : "Endgame" }
}

public struct StationPreset: Codable, Identifiable, Hashable, Sendable {
    public enum Art: String, CaseIterable, Codable, Sendable {
        case mindscape = "M6 Mindscape"
        case portrait = "Agent Portrait"
        case boss = "Boss Art"
        case photo = "Custom Photo"
        case hardware = "Hardware Only"
    }

    public enum Frame: String, CaseIterable, Codable, Sendable {
        case stock = "Stock"
        case bleed = "Full Bleed"
        case chamfer = "Chamfer"
        case randomPlay = "Random Play"
        case smoked = "Smoked Acrylic"
        case contactPrint = "Contact Print"

        public var paid: Bool { self != .stock && self != .bleed }
    }

    public enum Focus: String, CaseIterable, Codable, Sendable {
        case dual = "DA + SD"
        case assault = "DA Focus"
        case shiyu = "SD Focus"
    }

    public enum Weekly: String, CaseIterable, Codable, Sendable {
        case ridu = "Ridu Weekly"
        case void = "Lost Void"
        case hunt = "Notorious Hunt"
    }

    public var id = UUID()
    public var uid: GameUID
    public var name: String
    public var kind: PublicWidgetKind = .station
    public var art: Art = .hardware
    public var agent: AgentID?
    public var bossCycle: Int?
    public var bossName: String?
    public var frame: Frame = .stock
    public var graphite = false
    public var zoom = 1.0
    public var x = 0.0
    public var y = 0.0
    public var darkEdges = false
    public var focus: Focus = .dual
    public var weekly: Weekly = .ridu
    public var reserve = true
    public var bonus = true
    public var scores = true
    public var maskAll = false

    public init(uid: GameUID, name: String) {
        self.uid = uid
        self.name = name
    }

    #if RIDU_PAID_PASS || DEBUG
    public func resolved(for access: StationCraft) -> Self {
        access.collections.contains(.frames) ? self : withFreeFrame
    }
    #endif

    public var withFreeFrame: Self {
        guard frame.paid else { return self }
        var copy = self
        copy.frame = art == .hardware ? .stock : .bleed
        return copy
    }
}
