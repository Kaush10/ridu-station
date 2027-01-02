import Foundation

public struct CatalogBangboo: Hashable, Codable, Sendable {
    public let id: Int?
    public let name: String
    public let rarity: Rarity
    public let attribute: Attribute?
    public let faction: String?
    public let portrait: URL?
}

extension CatalogBangboo {
    private enum CodingKeys: String, CodingKey {
        case id, name, rarity, attribute, faction, portrait
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(Int.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        rarity = try c.decode(Rarity.self, forKey: .rarity)
        attribute = try? c.decodeIfPresent(Attribute.self, forKey: .attribute)
        faction = try? c.decodeIfPresent(String.self, forKey: .faction)
        portrait = try? c.decodeIfPresent(URL.self, forKey: .portrait)
    }
}

public struct CatalogWEngine: Hashable, Codable, Sendable {
    public let id: Int
    public let name: String
    public let rarity: Rarity
    public let specialty: Specialty
    public let icon: URL

    /// Enka labels signature icons with the agent ID, for example `Weapon_S_1161.png`.
    public var signatureAgent: AgentID? {
        let rankByte: UInt8
        switch rarity {
        case .s: rankByte = 0x53 // 'S'
        case .a: rankByte = 0x41 // 'A'
        default: return nil
        }
        if icon.baseURL == nil {
            let abs = icon.absoluteString
            if let fast = abs.utf8.withContiguousStorageIfAvailable({ buf -> (handled: Bool, id: AgentID?) in
                guard let ptr = buf.baseAddress else { return (true, nil) }
                let n = buf.count
                guard n >= 25 else { return (false, nil) }
                let schemeLen: Int
                if ptr[0] == 0x68 && ptr[1] == 0x74 && ptr[2] == 0x74 && ptr[3] == 0x70 {
                    if ptr[4] == 0x73 && ptr[5] == 0x3A && ptr[6] == 0x2F && ptr[7] == 0x2F {
                        schemeLen = 8
                    } else if ptr[4] == 0x3A && ptr[5] == 0x2F && ptr[6] == 0x2F {
                        schemeLen = 7
                    } else {
                        return (false, nil)
                    }
                } else {
                    return (false, nil)
                }
                if ptr[n &- 1] == 0x2F { return (false, nil) }
                var lastSlash = -1
                var i = schemeLen
                while i < n {
                    let b = ptr[i]
                    if b == 0x3F || b == 0x23 || b == 0x25 { return (false, nil) }
                    if b == 0x2F { lastSlash = i }
                    i &+= 1
                }
                guard lastSlash > schemeLen else { return (true, nil) }
                let start = lastSlash &+ 1
                guard n &- start == 17 else { return (true, nil) }
                guard ptr[start] == 0x57, ptr[start &+ 1] == 0x65, ptr[start &+ 2] == 0x61,
                      ptr[start &+ 3] == 0x70, ptr[start &+ 4] == 0x6F, ptr[start &+ 5] == 0x6E,
                      ptr[start &+ 6] == 0x5F, ptr[start &+ 7] == rankByte, ptr[start &+ 8] == 0x5F,
                      ptr[start &+ 13] == 0x2E, ptr[start &+ 14] == 0x70, ptr[start &+ 15] == 0x6E,
                      ptr[start &+ 16] == 0x67 else { return (true, nil) }
                let d0 = ptr[start &+ 9] &- 0x30
                let d1 = ptr[start &+ 10] &- 0x30
                let d2 = ptr[start &+ 11] &- 0x30
                let d3 = ptr[start &+ 12] &- 0x30
                guard d0 <= 9, d1 <= 9, d2 <= 9, d3 <= 9 else { return (true, nil) }
                let id = Int(d0) * 1000 &+ Int(d1) * 100 &+ Int(d2) * 10 &+ Int(d3)
                return (true, AgentID(id))
            }), fast.handled {
                return fast.id
            }
        }
        let name = icon.lastPathComponent
        let utf8 = name.utf8
        guard utf8.count == 17, name.hasPrefix("Weapon_"), name.hasSuffix(".png") else { return nil }
        var idx = utf8.index(utf8.startIndex, offsetBy: 7)
        guard utf8[idx] == rankByte else { return nil }
        idx = utf8.index(after: idx)
        guard utf8[idx] == 0x5F else { return nil }
        var id = 0
        for _ in 0..<4 {
            idx = utf8.index(after: idx)
            let b = utf8[idx]
            guard b >= 0x30 && b <= 0x39 else { return nil }
            id = id * 10 + Int(b - 0x30)
        }
        return AgentID(id)
    }
}
