import Foundation
import StationCore

/// The activity feed describes rewards in English, without item IDs or icon URLs.
struct EventReward: Hashable {
    let name: String
    let kind: String
    let art: EventsArt

    init(_ reward: String, catalog: PublicCatalog, forCover: Bool = false) {
        let item = PublicReward(reward)
        let parts = item.name.split(separator: " ", maxSplits: 1)
        let leadingCount = parts.count == 2 ? Int(parts[0].replacingOccurrences(of: ",", with: "")) : nil
        let label = leadingCount == nil ? item.name : String(parts[1])
        let resolved = Self.resolve(label, catalog: catalog, forCover: forCover)
        name = resolved.name
        if let count = item.count ?? leadingCount {
            kind = "\(resolved.kind) ×\(count.formatted())"
        } else {
            kind = resolved.kind
        }
        art = resolved.art
    }

    private init(_ name: String, _ kind: String, _ url: URL?, wide: Bool = false) {
        self.name = name
        self.kind = kind
        art = url.map { wide ? .cover($0) : .reward($0) } ?? .none
    }

    private static func resolve(_ label: String, catalog: PublicCatalog, forCover: Bool) -> Self {
        let key = label.lowercased()
        switch key {
        case "polychrome", "polychromes":
            return Self(label, "Currency", EventsArt.wikiIcon("4/4c/Item_Polychrome.png"))
        case "boopon", "boopons":
            return Self(label, "Signal Search", EventsArt.wikiIcon("d/dd/Item_Boopon.png"))
        case "master tape", "master tapes":
            return Self(label, "Signal Search", EventsArt.wikiIcon("4/44/Item_Master_Tape.png"))
        case "encrypted master tape", "encrypted master tapes":
            return Self(label, "Signal Search", EventsArt.wikiIcon("4/40/Item_Encrypted_Master_Tape.png"))
        case "denny", "dennies":
            return Self(label, "Currency", CodexArtwork.materialIcon(named: "Denny"))
        case "hamster cage pass", "hamster cage passes":
            return Self("Hamster Cage", "Pass", CodexArtwork.materialIcon(named: "Hamster Cage Pass"))
        default: break
        }

        func after(_ marker: String) -> String? {
            guard let match = label.range(of: marker, options: .caseInsensitive) else { return nil }
            return String(label[match.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: " \"“”"))
        }

        if let title = after("title ") {
            return Self(title, "Event title", EventsArt.wikiIcon("9/9b/Item_Title.png"))
        }
        if let accessory = after("proxy accessory ") {
            return Self(accessory, "Proxy accessory", EventsArt.wikiIcon("0/06/Icon_Agent_Outfit.png"))
        }
        if let card = after("namecard ") ?? (key == "namecard" ? "Namecard" : nil) {
            let file = card == "Tea Party Master" ? "ImgCardEvent33" : "ImgCardCommon01"
            return Self(card, "Namecard", URL(string: "https://enka.network/ui/zzz/\(file).png"), wide: true)
        }
        if key.hasPrefix("upgrade supplies") || key.hasSuffix("upgrade materials") {
            let level = after("Lv. ").map { " · Lv. \($0)" } ?? ""
            return Self("Upgrade materials", "Supplies" + level, EventsArt.wikiIcon("e/e9/Item_Training_Resources_Supply.png"))
        }
        if let agent = catalog.agent(named: after("agent ") ?? label) {
            return Self(agent.name, "Agent", forCover ? agent.portrait : agent.circleIcon)
        }
        let bangbooName = after("bangboo ") ?? label
        if let bangboo = catalog.bangboos.first(where: { $0.name.caseInsensitiveCompare(bangbooName) == .orderedSame }) {
            let icon = forCover ? nil : CodexArtwork.bangbooIcon(bangboo)
            return Self(bangboo.name, "Bangboo", icon ?? CodexArtwork.bangbooPortrait(bangboo) ?? bangboo.portrait)
        }
        let engineName = after("w-engine ") ?? label
        if let engine = catalog.wEngines.first(where: { $0.name.caseInsensitiveCompare(engineName) == .orderedSame }) {
            return Self(engine.name, "W-Engine", engine.icon)
        }
        let setName = after("drive disc ") ?? label
        if let set = catalog.discSets.first(where: { $0.name.caseInsensitiveCompare(setName) == .orderedSame }) {
            let pieces = key.hasPrefix("two-piece") ? " ×2" : key.hasPrefix("four-piece") ? " ×4" : ""
            return Self(set.name, "Drive Disc" + pieces, CodexArtwork.discFace(for: set))
        }
        let singular = label.replacingOccurrences(of: "Copies", with: "Copy")
        let material = singular.hasSuffix("s") ? String(singular.dropLast()) : singular
        let icon = CodexArtwork.materialIcon(named: label) ?? CodexArtwork.materialIcon(named: material)
        return Self(label, icon == nil ? "Reward" : "Material", icon)
    }
}
