import Foundation

enum CatalogSample {
    static let fixtureNow = ISO8601DateFormatter().date(from: "2026-12-04T09:41:00-05:00")!

    static func agent(_ id: Int, _ name: String) -> [String: Any] {
        ["id": id, "name": name, "fullName": name, "rarity": "S", "specialty": "Attack", "attribute": "Ice",
         "portrait": "https://enka.network/ui/zzz/IconRole\(id).png",
         "circleIcon": "https://enka.network/ui/zzz/IconRoleCircle\(id).png"]
    }

    static func discSet(_ id: Int, domain: String) -> [String: Any] {
        ["id": id, "name": "Set \(id)", "twoPiece": ["text": "ATK +10%", "stat": ["stat": "atkPercent", "value": 10]],
         "fourPiece": "Four piece text", "routineCleanup": domain]
    }

    static func code(_ code: String, regions: [String], expires: String? = nil) -> [String: Any] {
        var entry: [String: Any] = ["code": code, "rewards": ["Polychrome ×60"], "firstSeen": "2026-11-20T00:00:00Z",
                                    "regions": regions, "source": "https://example.test/codes"]
        entry["expires"] = expires
        return entry
    }

    static func json(schemaVersion: Int = 1, generatedAt: String = "2030-01-01T00:00:00Z",
                     agents: [[String: Any]] = [agent(1091, "Miyabi")],
                     discSets: [[String: Any]] = [discSet(31600, domain: "Monster and Weirdo"),
                                                  discSet(32300, domain: "Monster and Weirdo")],
                     coming: [[String: Any]] = [], codes: [[String: Any]] = [],
                     endgame: [String: Any]? = nil) -> Data {
        var document: [String: Any] = [
            "schemaVersion": schemaVersion, "generatedAt": generatedAt, "agents": agents, "wEngines": [],
            "bangboos": [["id": 53001, "name": "Penguinboo", "rarity": "A"]], "discSets": discSets,
            "coming": coming, "codes": codes,
        ]
        document["endgame"] = endgame
        return try! JSONSerialization.data(withJSONObject: document)
    }
}
