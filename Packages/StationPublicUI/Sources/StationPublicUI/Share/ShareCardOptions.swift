import CoreGraphics
import Foundation
import StationCore

/// The finish a share card is cast in. Hardware comes with the app; the other three are packs.
nonisolated enum ShareCardSkin: String, CaseIterable, Codable, Identifiable, Sendable {
    case hardware, crtBroadcast, interKnotPress, titanium

    enum Access: String, Codable, Sendable { case free, pack }

    var id: String { rawValue }
    var access: Access { self == .hardware ? .free : .pack }

    var title: String {
        switch self {
        case .hardware: "Hardware"
        case .crtBroadcast: "CRT Broadcast"
        case .interKnotPress: "Inter-Knot Press"
        case .titanium: "Titanium"
        }
    }
}

nonisolated enum ShareCardOrientation: String, CaseIterable, Codable, Identifiable, Sendable {
    case portrait, landscape

    var id: String { rawValue }
}

/// What a player lets the card say about them.
nonisolated struct ShareCardPrivacy: Hashable, Codable, Sendable {
    var showsUID = true
    var showsServer = true
    /// Each disc's tier, roll total and upgrade counts. The build grade stays either way.
    var showsSlotBreakdown = true
}

/// The player a card belongs to, as its header prints them.
nonisolated struct ShareCardOwner: Hashable, Sendable {
    let nickname: String
    let level: Int
    let uid: String
    let server: String

    init(nickname: String, level: Int, uid: String, server: String) {
        self.nickname = nickname
        self.level = level
        self.uid = uid
        self.server = server
    }

    @MainActor init(nickname: String, level: Int, uid: GameUID, region: ServerRegion) {
        self.init(nickname: nickname, level: level, uid: uid.rawValue, server: EventsFormat.regionName(region))
    }

    /// "100 391 824": digits grouped in threes from the right.
    static func grouped(_ digits: String) -> String {
        var groups: [Substring] = []
        var rest = Substring(digits)
        while rest.count > 3 {
            groups.insert(rest.suffix(3), at: 0)
            rest = rest.dropLast(3)
        }
        return ([rest] + groups).joined(separator: " ")
    }

    /// The header line beside the name: Inter-Knot level, then the server when the player shows it.
    func standing(_ privacy: ShareCardPrivacy) -> [String] {
        ["IK \(level)"] + (privacy.showsServer ? [server] : [])
    }
}
